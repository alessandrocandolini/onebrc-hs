{-# LANGUAGE DerivingVia #-}

module App where

import Args (Args (..), Command (..), parseArgs)
import Data.Attoparsec.ByteString (Parser, parseOnly, sepBy)
import Data.Attoparsec.ByteString.Char8 (char, double, endOfInput, takeTill, takeWhile1)
import Data.ByteString.Char8 (ByteString)
import qualified Data.ByteString.Char8 as B
import Data.Semigroup (Sum (..))
import Options.Applicative (handleParseResult)
import System.Environment (getArgs)

newtype StationName = StationName ByteString deriving (Eq, Show)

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

averageTemperature :: Stats -> Temperature
averageTemperature (Stats _ _ (Temperature t) c) = Temperature $ t / fromIntegral c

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
  print measurementsOrError

stationNameParser :: Parser StationName
stationNameParser = (StationName <$> takeTill (== ';')) <* char ';'

temperatureParser :: Parser Temperature
temperatureParser = Temperature <$> double

measurementParser :: Parser Measurement
measurementParser = Measurement <$> stationNameParser <*> temperatureParser

parser :: Parser [Measurement]
parser = sepBy measurementParser (char '\n')
