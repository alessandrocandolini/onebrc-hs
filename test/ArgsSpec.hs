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

  it "defaults run to measurements.txt and the fold method" $
    parseArgsMaybe ["run"]
      `shouldBe` Right (Args (Flags NotVerbose) (Run "measurements.txt" Fold ReadFile))

  it "accepts an explicit file using -f" $
    parseArgsMaybe ["run", "-f", "data/input.txt"]
      `shouldBe` Right (Args (Flags NotVerbose) (Run "data/input.txt" Fold ReadFile))

  it "accepts an explicit file using --file" $
    parseArgsMaybe ["run", "--file", "/tmp/input.txt"]
      `shouldBe` Right (Args (Flags NotVerbose) (Run "/tmp/input.txt" Fold ReadFile))

  it "accepts a file path containing spaces alongside verbose output" $
    parseArgsMaybe ["-v", "run", "-f", "data/my measurements.txt"]
      `shouldBe` Right (Args (Flags Verbose) (Run "data/my measurements.txt" Fold ReadFile))

  mapM_ (\(name, selectedMethod) ->
    it ("selects the " <> name <> " method") $
      parseArgsMaybe ["run", "--method", name, "-f", "data/input.txt"]
        `shouldBe` Right (Args (Flags NotVerbose) (Run "data/input.txt" selectedMethod ReadFile)))
    [("conduit", Conduit), ("list", List), ("fold", Fold), ("external-fold", ExternalFold), ("bytestring-lexing", ByteStringLexing), ("flatparse", FlatParse)]

  mapM_ (\(name, selectedMethod) ->
    it ("enables mmap with the " <> name <> " method") $
      parseArgsMaybe ["run", "--mmap", "--method", name, "-f", "data/input.txt"]
        `shouldBe` Right (Args (Flags NotVerbose) (Run "data/input.txt" selectedMethod MMap)))
    [("conduit", Conduit), ("list", List), ("fold", Fold), ("external-fold", ExternalFold), ("bytestring-lexing", ByteStringLexing), ("flatparse", FlatParse)]

  it "enables mmap with the default file and method" $
    parseArgsMaybe ["run", "--mmap"]
      `shouldBe` Right (Args (Flags NotVerbose) (Run "measurements.txt" Fold MMap))

  it "keeps mmap specific to run" $
    parseArgsMaybe ["doctor", "--mmap"] `shouldSatisfy` isLeft

  it "rejects an unknown method" $
    parseArgsMaybe ["run", "--method", "unknown"] `shouldSatisfy` isLeft

  it "rejects --method without a value" $
    parseArgsMaybe ["run", "--method"] `shouldSatisfy` isLeft

  it "keeps the method option specific to run" $
    parseArgsMaybe ["doctor", "--method", "fold"] `shouldSatisfy` isLeft

  it "rejects -f without a file path" $
    parseArgsMaybe ["run", "-f"] `shouldSatisfy` isLeft

  it "rejects --file without a file path" $
    parseArgsMaybe ["run", "--file"] `shouldSatisfy` isLeft

  it "keeps the file option specific to run" $
    parseArgsMaybe ["doctor", "-f", "data/input.txt"] `shouldSatisfy` isLeft

  it "requires a subcommand" $
    parseArgsMaybe [] `shouldSatisfy` isLeft

  it "shows the file and method options in run help" $
    case parseArgs ["run", "--help"] of
      Failure failure -> do
        let (message, exitCode) = renderFailure failure "onebrc-hs"
        exitCode `shouldBe` ExitSuccess
        message `shouldSatisfy` isInfixOf "--file"
        message `shouldSatisfy` isInfixOf "measurements.txt"
        message `shouldSatisfy` isInfixOf "--method"
        message `shouldSatisfy` isInfixOf "--mmap"
        message `shouldSatisfy` isInfixOf "conduit|list|fold|external-fold|bytestring-lexing|flatparse"
        message `shouldSatisfy` isInfixOf "default: fold"
      _ -> expectationFailure "Expected run help"
