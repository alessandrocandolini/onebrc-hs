module ArgsSpec where

import Args
import Data.Either (isLeft)
import Data.List (isInfixOf)
import Options.Applicative (ParserResult (..), renderFailure)
import System.Exit (ExitCode (ExitSuccess))
import Test.Hspec

parseArgsMaybe :: [String] -> Either String Args
parseArgsMaybe = transform . parseArgs where
  transform (Success a) = Right a
  transform (Failure failure) = Left (show failure)
  transform (CompletionInvoked _) = Left "completion"

spec :: Spec
spec = describe "Args parser" $ do
  it "still parses doctor with verbose output" $
    parseArgsMaybe ["-v", "doctor"]
      `shouldBe` Right (Args (Flags Verbose) Doctor)

  it "still parses doctor without verbose output" $
    parseArgsMaybe ["doctor"]
      `shouldBe` Right (Args (Flags NotVerbose) Doctor)

  it "defaults run to measurements.txt" $
    parseArgsMaybe ["run"]
      `shouldBe` Right (Args (Flags NotVerbose) (Run "measurements.txt"))

  it "accepts an explicit file using -f" $
    parseArgsMaybe ["run", "-f", "data/input.txt"]
      `shouldBe` Right (Args (Flags NotVerbose) (Run "data/input.txt"))

  it "accepts an explicit file using --file" $
    parseArgsMaybe ["run", "--file", "/tmp/input.txt"]
      `shouldBe` Right (Args (Flags NotVerbose) (Run "/tmp/input.txt"))

  it "accepts a file path containing spaces alongside verbose output" $
    parseArgsMaybe ["-v", "run", "-f", "data/my measurements.txt"]
      `shouldBe` Right (Args (Flags Verbose) (Run "data/my measurements.txt"))

  it "rejects -f without a file path" $
    parseArgsMaybe ["run", "-f"] `shouldSatisfy` isLeft

  it "rejects --file without a file path" $
    parseArgsMaybe ["run", "--file"] `shouldSatisfy` isLeft

  it "keeps the file option specific to run" $
    parseArgsMaybe ["doctor", "-f", "data/input.txt"] `shouldSatisfy` isLeft

  it "requires a subcommand" $
    parseArgsMaybe [] `shouldSatisfy` isLeft

  it "shows the file option in run help" $
    case parseArgs ["run", "--help"] of
      Failure failure -> do
        let (message, exitCode) = renderFailure failure "onebrc-hs"
        exitCode `shouldBe` ExitSuccess
        message `shouldSatisfy` isInfixOf "--file"
        message `shouldSatisfy` isInfixOf "measurements.txt"
      _ -> expectationFailure "Expected run help"
