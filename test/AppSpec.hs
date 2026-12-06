module AppSpec where

import App
import qualified Data.Attoparsec.ByteString as A
import Test.Hspec
import Test.Hspec.QuickCheck
import Test.QuickCheck.Property

spec :: Spec
spec = describe "Simple test" $ do

     it "example-based unit test" $
        1 `shouldBe` 1

     prop "property-based unit test" $
        \l -> reverse ( reverse l ) == ( l::[Int])

     it "parses a station and negative temperature, consuming all input" $
        A.parseOnly (entryParser <* A.endOfInput) "Oslo;-12.5"
          `shouldBe` Right (Entry (StationName "Oslo") (Temperature (-12.5)))

     it "parses a station and positive temperature, consuming all input" $
        A.parseOnly (entryParser <* A.endOfInput) "Oslo;12.5"
          `shouldBe` Right (Entry (StationName "Oslo") (Temperature 12.5))
