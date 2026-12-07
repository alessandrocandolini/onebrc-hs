{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE DerivingVia #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE StrictData #-}

module App where

import Args (Args (..), Command (..), InputMode (..), Method (..), parseArgs)
import Control.Monad (unless)
import Data.Attoparsec.ByteString (IResult (..), Parser, anyWord8, parse, parseOnly, peekWord8, sepBy)
import Data.Attoparsec.ByteString.Char8 (char, decimal, double, sepBy', takeTill, takeWhile1)
import Data.ByteString.Char8 (ByteString)
import qualified Data.ByteString.Char8 as B
import qualified Data.ByteString.Lex.Fractional as Lex
import Data.Conduit (ConduitT, runConduit, yield, (.|))
import Data.Conduit.Attoparsec (conduitParser)
import qualified Data.Conduit.Combinators as C
import qualified Data.Map.Strict as M
import Data.Semigroup (Sum (..))
import qualified FlatParse.Basic as FP
import Options.Applicative (handleParseResult)
import System.Environment (getArgs)
import System.IO.MMap (mmapFileByteString)
import Text.Printf (printf)

newtype StationName = StationName ByteString deriving (Eq, Show, Ord)

newtype Temperature = Temperature Double
  deriving (Eq, Show, Ord)
  deriving (Semigroup) via (Sum Double)

data Measurement = Measurement StationName Temperature deriving (Eq, Show)

data Stats = Stats
  { minTemperature :: Temperature
  , maxTemperature :: Temperature
  , accumulateTemperatures :: Temperature
  , totalNumberOfMeasurements :: Int
  }
  deriving (Eq, Show)

type AccumulatedStats = M.Map StationName Stats

initStats :: Temperature -> Stats
initStats t = Stats t t t 1

updateStats :: Temperature -> Stats -> Stats
updateStats t (Stats a b c n) = Stats (min a t) (max b t) (c <> t) (n + 1)

averageTemperature :: Stats -> Temperature
averageTemperature (Stats _ _ (Temperature t) c) = Temperature $ t / fromIntegral c

insertOrUpdate :: (Ord a) => (c -> b) -> (c -> b -> b) -> a -> c -> M.Map a b -> M.Map a b
insertOrUpdate p q a c = M.alter p' a
 where
  p' Nothing = Just (p c)
  p' (Just b) = Just (q c b)

feedMeasurementToStats :: Measurement -> AccumulatedStats -> AccumulatedStats
feedMeasurementToStats (Measurement s t) = insertOrUpdate initStats updateStats s t

aggregate :: [Measurement] -> AccumulatedStats
aggregate = foldl' (flip feedMeasurementToStats) M.empty

aggregateStats :: ByteString -> ConduitT () o IO AccumulatedStats
aggregateStats bytes =
  unless (B.null bytes) (yield bytes)
    .| conduitParser (measurementParser <* char '\n')
    .| C.map snd
    .| C.foldl (flip feedMeasurementToStats) M.empty

formatTemperature :: Temperature -> ByteString
formatTemperature (Temperature t) = B.pack (printf "%.1f" t)

formatResults :: AccumulatedStats -> ByteString
formatResults stats =
  "{" <> B.intercalate ", " (map formatStation (M.toAscList stats)) <> "}"
 where
  formatStation (StationName station, stationStats) =
    station
      <> "="
      <> B.intercalate
        "/"
        ( map
            formatTemperature
            [ minTemperature stationStats
            , averageTemperature stationStats
            , maxTemperature stationStats
            ]
        )

program :: IO ()
program =
  getArgs >>= (handleParseResult . parseArgs) >>= program'

program' :: Args -> IO ()
program' (Args _ Doctor) = putStrLn "hello!"
program' (Args _ (Run filepath method inputMode)) = case method of
  Conduit -> runStreaming inputMode filepath
  List -> run inputMode filepath
  Fold -> runFold inputMode filepath
  ExternalFold -> runExternalFold inputMode filepath
  ByteStringLexing -> runLexing inputMode filepath
  FlatParse -> runFlatParse inputMode filepath

readInput :: InputMode -> FilePath -> IO ByteString
readInput ReadFile filepath = B.readFile filepath
readInput MMap filepath = mmapFileByteString filepath Nothing

run :: InputMode -> FilePath -> IO ()
run inputMode filepath = do
  bytes <- readInput inputMode filepath
  let measurementsOrError = parseOnly parser bytes
  let resultsOrError = fmap (formatResults . aggregate) measurementsOrError
  case resultsOrError of
    Right res -> B.putStrLn res
    Left e -> putStrLn e

runStreaming :: InputMode -> FilePath -> IO ()
runStreaming inputMode filepath = do
  bytes <- readInput inputMode filepath
  stats <- runConduit (aggregateStats bytes)
  B.putStrLn (formatResults stats)

runFold :: InputMode -> FilePath -> IO ()
runFold inputMode filepath = do
  bytes <- readInput inputMode filepath
  case parseOnly aggregateStatsParser bytes of
    Right stats -> B.putStrLn (formatResults stats)
    Left e -> putStrLn e

runExternalFold :: InputMode -> FilePath -> IO ()
runExternalFold inputMode filepath = do
  bytes <- readInput inputMode filepath
  case foldRecords (flip feedMeasurementToStats) M.empty bytes of
    Right stats -> B.putStrLn (formatResults stats)
    Left e -> putStrLn e

runLexing :: InputMode -> FilePath -> IO ()
runLexing inputMode filepath = do
  bytes <- readInput inputMode filepath
  case foldLexingRecords (flip feedMeasurementToStats) M.empty bytes of
    Right stats -> B.putStrLn (formatResults stats)
    Left e -> putStrLn e

runFlatParse :: InputMode -> FilePath -> IO ()
runFlatParse inputMode filepath = do
  bytes <- readInput inputMode filepath
  case foldFlatParseRecords (flip feedMeasurementToStats) M.empty bytes of
    Right stats -> B.putStrLn (formatResults stats)
    Left e -> putStrLn e

-- Controlled input: station;temperature followed by a newline.
foldLexingRecords :: (s -> Measurement -> s) -> s -> ByteString -> Either String s
foldLexingRecords step = go
 where
  go !acc bytes
    | B.null bytes = Right acc
    | otherwise =
        let (station, remaining) = B.break (== ';') bytes
         in case Lex.readSigned Lex.readDecimal (B.drop 1 remaining) of
              Nothing -> Left "Invalid temperature"
              Just (temperature, rest) ->
                go
                  (step acc (Measurement (StationName station) (Temperature temperature)))
                  (B.drop 1 rest)

flatParseTemperatureParser :: FP.Parser () Temperature
flatParseTemperatureParser =
  FP.withOption
    (FP.skipSatisfyAscii (== '-'))
    (\_ -> Temperature . negate <$> magnitude)
    (Temperature <$> magnitude)
 where
  magnitude = do
    whole <- FP.anyAsciiDecimalInt
    FP.skipSatisfyAscii (== '.')
    fraction <- FP.anyWord8
    let tenths = whole * 10 + fromIntegral fraction - 48
    pure $! fromIntegral tenths / 10

flatParseMeasurementParser :: FP.Parser () Measurement
flatParseMeasurementParser = do
  station <- FP.byteStringOf skipStation
  FP.skip 1
  temperature <- flatParseTemperatureParser
  FP.skipSatisfyAscii (== '\n')
  pure $! Measurement (StationName station) temperature
 where
  -- Scan bytes without decoding UTF-8; leave the semicolon outside the slice.
  skipStation = do
    byte <- FP.anyWord8
    if byte == 59 then FP.skipBack 1 else skipStation

foldFlatParseRecords :: (s -> Measurement -> s) -> s -> ByteString -> Either String s
foldFlatParseRecords step = go
 where
  go !acc bytes
    | B.null bytes = Right acc
    | otherwise = case FP.runParser flatParseMeasurementParser bytes of
        FP.OK measurement remaining -> go (step acc measurement) remaining
        FP.Fail -> Left "Invalid measurement"
        FP.Err () -> Left "Invalid measurement"

foldRecords :: (s -> Measurement -> s) -> s -> ByteString -> Either String s
foldRecords step = go
 where
  go !acc bytes
    | B.null bytes = Right acc
    | otherwise = consume acc (parse (measurementParser <* char '\n') bytes)

  consume !acc = \case
    Done remaining measurement -> go (step acc measurement) remaining
    -- The whole input is already available, so an empty feed signals EOF.
    Partial continue -> consume acc (continue B.empty)
    Fail _ _ message -> Left message

aggregateStatsParser :: Parser AccumulatedStats
aggregateStatsParser = go M.empty
 where
  go !stats =
    peekWord8 >>= \case
      Nothing -> pure stats
      Just _ -> do
        measurement <- measurementParser <* char '\n'
        go (feedMeasurementToStats measurement stats)

stationNameParser :: Parser StationName
stationNameParser = (StationName <$> takeTill (== ';')) <* char ';'

temperatureParser :: Parser Temperature
temperatureParser = Temperature <$> double

bespokeTemperatureParser :: Parser Temperature
bespokeTemperatureParser = do
  negative <-
    peekWord8 >>= \case
      Just 45 -> anyWord8 *> pure True
      _ -> pure False
  whole <- decimal :: Parser Int
  _ <- char '.'
  fraction <- anyWord8
  let tenths = whole * 10 + fromIntegral fraction - 48
      value = fromIntegral tenths / 10
  pure (Temperature (if negative then negate value else value))

measurementParser :: Parser Measurement
measurementParser = Measurement <$> stationNameParser <*> bespokeTemperatureParser

parser :: Parser [Measurement]
parser = sepBy' measurementParser (char '\n')
