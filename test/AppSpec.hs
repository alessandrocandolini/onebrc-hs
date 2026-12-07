module AppSpec where

import App
import Data.Attoparsec.ByteString
import qualified Data.ByteString.Char8 as B
import Data.Conduit (runConduit)
import qualified Data.Map.Strict as M
import Data.Text.Encoding (encodeUtf8)
import Test.Hspec
import Test.Hspec.QuickCheck
import Test.QuickCheck (Arbitrary (arbitrary), NonEmptyList (..))
import Test.QuickCheck.Function (Fun (..))
import Test.QuickCheck.Property

instance Arbitrary Temperature where
  arbitrary = Temperature <$> arbitrary

spec :: Spec
spec = describe "Simple test" $ do
  it "parses a station and negative temperature, consuming all input" $
    parseOnly (measurementParser <* endOfInput) "Oslo;-12.5"
      `shouldBe` Right (Measurement (StationName "Oslo") (Temperature (-12.5)))

  it "parses a station and positive temperature, consuming all input" $
    parseOnly (measurementParser <* endOfInput) "Oslo;12.5"
      `shouldBe` Right (Measurement (StationName "Oslo") (Temperature 12.5))

  describe "bespokeTemperatureParser" $ do
    it "matches double for every tenth from -99.9 to 99.9" $
      mapM_
        (\tenths -> do
          let magnitude = abs tenths
              input = B.pack $
                (if tenths < 0 then "-" else "")
                  <> show (magnitude `div` 10)
                  <> "."
                  <> show (magnitude `mod` 10)
          parseOnly (bespokeTemperatureParser <* endOfInput) input
            `shouldBe` parseOnly (temperatureParser <* endOfInput) input)
        [-999 .. 999 :: Int]

    it "preserves negative zero" $
      case parseOnly bespokeTemperatureParser "-0.0" of
        Right (Temperature t) -> isNegativeZero t `shouldBe` True
        Left err -> expectationFailure err

    it "leaves the newline for the record parser" $
      parseOnly ((,) <$> bespokeTemperatureParser <*> takeByteString) "-9.8\nOslo;1.0\n"
        `shouldBe` Right (Temperature (-9.8), "\nOslo;1.0\n")

  describe "aggregateStats" $ do
    it "aggregates empty input" $
      runConduit (aggregateStats "") `shouldReturn` M.empty

    it "aggregates newline-terminated measurements for repeated and UTF-8 stations" $ do
      let input = encodeUtf8 "Zürich;10.0\nBerlin;-2.5\nZürich;11.0"
          expected = M.fromList
            [ (StationName (encodeUtf8 "Zürich"), Stats (Temperature 10) (Temperature 11) (Temperature 21) 2)
            , (StationName "Berlin", initStats (Temperature (-2.5)))
            ]
      runConduit (aggregateStats (input <> "\n")) `shouldReturn` expected

    prop "all streaming folds match the original list parser and aggregation" $
      \readings -> ioProperty $ do
        let row (station, tenths) =
              B.pack (show (station `mod` 5) <> ";" <> show (fromIntegral (tenths `mod` 1999 - 999) / 10 :: Double))
            input = B.unlines (map row (readings :: [(Int, Int)]))
            expected = aggregate <$> parseOnly parser input
        actual <- runConduit (aggregateStats input)
        pure $ conjoin
          [ Right actual === expected
          , parseOnly aggregateStatsParser input === expected
          , foldRecords (flip feedMeasurementToStats) M.empty input === expected
          , foldLexingRecords (flip feedMeasurementToStats) M.empty input === expected
          , foldFlatParseRecords (flip feedMeasurementToStats) M.empty input === expected
          ]

  describe "aggregateStatsParser" $ do
    it "aggregates empty input" $
      parseOnly aggregateStatsParser "" `shouldBe` Right M.empty

    it "aggregates newline-terminated measurements for repeated and UTF-8 stations" $
      let input = encodeUtf8 "Zürich;10.0\nBerlin;-2.5\nZürich;11.0\n"
          expected = M.fromList
            [ (StationName (encodeUtf8 "Zürich"), Stats (Temperature 10) (Temperature 11) (Temperature 21) 2)
            , (StationName "Berlin", initStats (Temperature (-2.5)))
            ]
       in parseOnly aggregateStatsParser input `shouldBe` Right expected

  describe "foldRecords" $ do
    it "returns the initial accumulator for empty input" $
      foldRecords (\n _ -> n + 1) (7 :: Int) "" `shouldBe` Right 7

    it "applies a non-map accumulator in record order" $
      foldRecords
        (\n (Measurement _ (Temperature t)) -> n * 10 + round t)
        (7 :: Int)
        "Oslo;1.0\nBerlin;2.0\n"
        `shouldBe` Right 712

  mapM_ (\(name, foldMeasurements) -> describe name $ do
    it "returns the initial accumulator for empty input" $
      let initial = [Measurement (StationName "Oslo") (Temperature 7)]
       in foldMeasurements (flip (:)) initial "" `shouldBe` Right initial

    it "matches Attoparsec record order, all tenths from -99.9 to 99.9, and UTF-8 names" $ do
      let station n = if even n then "Zürich" else "İzmir"
          row tenths = encodeUtf8 (station tenths) <> ";" <> B.pack (show (fromIntegral tenths / 10 :: Double))
          input = B.unlines (map row [-999 .. 999 :: Int])
      foldMeasurements (flip (:)) [] input `shouldBe` foldRecords (flip (:)) [] input

    it "preserves negative zero" $
      case foldMeasurements (flip (:)) [] "Oslo;-0.0\n" of
        Right [Measurement _ (Temperature t)] -> isNegativeZero t `shouldBe` True
        result -> expectationFailure ("Unexpected result: " <> show result))
    [("foldLexingRecords", foldLexingRecords), ("foldFlatParseRecords", foldFlatParseRecords)]

  describe "formatResults" $ do
    it "formats an empty result" $
      formatResults M.empty `shouldBe` "{}"

    it "orders stations and prints min/mean/max to one decimal, preserving UTF-8 names" $
      let zurich = StationName (encodeUtf8 "Zürich")
          berlin = StationName "Berlin"
          measurements =
            [ Measurement zurich (Temperature 10)
            , Measurement berlin (Temperature (-2.5))
            , Measurement zurich (Temperature 11)
            , Measurement zurich (Temperature 11)
            ]
       in formatResults (aggregate measurements)
            `shouldBe` encodeUtf8 "{Berlin=-2.5/-2.5/-2.5, Zürich=10.0/10.7/11.0}"

  describe "insertOrUpdate" $ do
    prop "always contains the supplied key, regardless of the initial map" $
      \(Fun _ create) (Fun _ update) key value initial ->
        let result =
              insertOrUpdate
                create
                (curry update)
                key
                (value :: Int)
                (initial :: M.Map Int Int)
         in M.member key result === True

    prop "leaves all other keys and their values unchanged" $
      \(Fun _ create) (Fun _ update) key value initial ->
        let result =
              insertOrUpdate
                create
                (curry update)
                key
                (value :: Int)
                (initial :: M.Map Int Int)
         in M.delete key result === M.delete key initial

  describe "aggregate" $ do
    prop "produces exactly one station with the statistics of its temperature list" $
      \(NonEmpty temperatures) ->
        let station = StationName "Oslo"
            measurements = Measurement station <$> temperatures
            expected =
              Stats
                { minTemperature = minimum temperatures
                , maxTemperature = maximum temperatures
                , accumulateTemperatures = Temperature (sum [t | Temperature t <- temperatures])
                , totalNumberOfMeasurements = length temperatures
                }
         in aggregate measurements === M.singleton station expected

    prop "records the minimum of a nonempty list of temperatures" $
      \(NonEmpty temperatures) ->
        fmap minTemperature (aggregateTemperatures temperatures)
          === Just (minimum temperatures)

    prop "records the maximum of a nonempty list of temperatures" $
      \(NonEmpty temperatures) ->
        fmap maxTemperature (aggregateTemperatures temperatures)
          === Just (maximum temperatures)

    prop "counts every measurement in a nonempty list of temperatures" $
      \(NonEmpty temperatures) ->
        fmap totalNumberOfMeasurements (aggregateTemperatures temperatures)
          === Just (length temperatures)

aggregateTemperatures :: [Temperature] -> Maybe Stats
aggregateTemperatures temperatures =
  M.lookup station (aggregate (map (Measurement station) temperatures))
 where
  station = StationName "Oslo"
