{-# LANGUAGE DerivingVia #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE StrictData #-}

module App where

import Args (Args (..), Command (..), parseArgs)
import Data.Attoparsec.ByteString (Parser, parseOnly, sepBy)
import Data.Attoparsec.ByteString.Char8 (char, double, endOfInput, sepBy', takeTill, takeWhile1)
import Data.ByteString.Char8 (ByteString)
import qualified Data.ByteString.Char8 as B
import qualified Data.Map.Strict as M
import Data.Semigroup (Sum (..))
import Options.Applicative (handleParseResult)
import System.Environment (getArgs)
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
program' (Args _ (Run filepath)) = run filepath

run :: FilePath -> IO ()
run filepath = do
  bytes <- B.readFile filepath
  let measurementsOrError = parseOnly parser bytes
  let resultsOrError = fmap (formatResults . aggregate) measurementsOrError
  case resultsOrError of
    Right res -> B.putStrLn res
    Left e -> putStrLn e

stationNameParser :: Parser StationName
stationNameParser = (StationName <$> takeTill (== ';')) <* char ';'

temperatureParser :: Parser Temperature
temperatureParser = Temperature <$> double

measurementParser :: Parser Measurement
measurementParser = Measurement <$> stationNameParser <*> temperatureParser

parser :: Parser [Measurement]
parser = sepBy' measurementParser (char '\n')
