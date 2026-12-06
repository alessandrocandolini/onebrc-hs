{-# LANGUAGE DerivingVia #-}

module App where

import Args (Args (..), Command (..), parseArgs)
import Data.Attoparsec.ByteString (Parser)
import Data.ByteString.Char8 (ByteString)
import Data.Semigroup (Sum (..))
import Options.Applicative (handleParseResult)
import System.Environment (getArgs)

newtype Temperature = Temperature Double
  deriving (Eq, Show) via Double
  deriving (Semigroup) via (Sum Double)

newtype StationName = StationName ByteString deriving (Eq, Show)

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
program' (Args _ (Run _)) = putStrLn "File processing is not implemented yet."

temperatureParser :: Parser Temperature
temperatureParser = undefined
