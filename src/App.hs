{-# LANGUAGE DerivingVia #-}

module App where

import Args (Args (..), Command (..), parseArgs)
import Data.Attoparsec.ByteString (Parser, sepBy)
import Data.Attoparsec.ByteString.Char8 (char, double, takeTill, takeWhile1)
import Data.ByteString.Char8 (ByteString)
import qualified Data.ByteString.Char8 as B
import Data.Semigroup (Sum (..))
import Options.Applicative (handleParseResult)
import System.Environment (getArgs)

newtype Temperature = Temperature Double
  deriving (Eq, Show) via Double
  deriving (Semigroup) via (Sum Double)

newtype StationName = StationName ByteString deriving (Eq, Show)

data Entry = Entry StationName Temperature deriving (Eq, Show)

data Station = Station
  { name :: StationName
  , min :: Temperature
  , max :: Temperature
  , count :: Int
  }
  deriving (Eq, Show)

averageTemperature :: Station -> Temperature
averageTemperature (Station _ (Temperature m1) (Temperature m2) c) = Temperature $ (m2 - m1) / fromIntegral c

program :: IO ()
program =
  getArgs >>= (handleParseResult . parseArgs) >>= program'

program' :: Args -> IO ()
program' (Args _ Doctor) = putStrLn "hello!"
program' (Args _ (Run filename)) = putStrLn $ "File processing is not implemented yet: " ++ show filename

temperatureParser :: Parser Temperature
temperatureParser = Temperature <$> double

stationNameParser :: Parser StationName
stationNameParser = (StationName <$> takeTill (== ';')) <* char ';'

entryParser :: Parser Entry
entryParser = Entry <$> stationNameParser <*> temperatureParser

entriesParser :: Parser [Entry]
entriesParser = sepBy entryParser (char '\n')
