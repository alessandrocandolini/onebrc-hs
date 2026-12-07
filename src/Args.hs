module Args where
import Options.Applicative

data Args = Args Flags Command deriving (Eq,Show)

data Command
    = Doctor
    | Run FilePath Method InputMode
    deriving (Eq, Show)

data Method = Conduit | List | Fold | ExternalFold | ByteStringLexing | FlatParse deriving (Eq, Show)

data InputMode = ReadFile | MMap deriving (Eq, Show)

data Verbosity = Verbose | NotVerbose deriving (Eq,Show)

newtype Flags = Flags Verbosity deriving (Eq,Show)

argsParser :: Parser Args
argsParser = Args <$> flags <*> commands

verbosity :: Parser Verbosity
verbosity = flag NotVerbose Verbose
  ( long "verbose" <> short 'v' <> help "Enable verbose output")

flags :: Parser Flags
flags = Flags <$> verbosity

inputFile :: Parser FilePath
inputFile = strOption
  ( long "file"
    <> short 'f'
    <> metavar "FILE"
    <> value "measurements.txt"
    <> showDefault
    <> help "Path of the input file"
  )

method :: Parser Method
method = option (eitherReader readMethod)
  ( long "method"
    <> metavar "conduit|list|fold|external-fold|bytestring-lexing|flatparse"
    <> value Fold
    <> showDefaultWith (const "fold")
    <> completeWith ["conduit", "list", "fold", "external-fold", "bytestring-lexing", "flatparse"]
    <> help "Aggregation method"
  )
 where
  readMethod "conduit" = Right Conduit
  readMethod "list" = Right List
  readMethod "fold" = Right Fold
  readMethod "external-fold" = Right ExternalFold
  readMethod "bytestring-lexing" = Right ByteStringLexing
  readMethod "flatparse" = Right FlatParse
  readMethod _ = Left "Expected conduit, list, fold, external-fold, bytestring-lexing, or flatparse"

inputMode :: Parser InputMode
inputMode = flag ReadFile MMap
  (long "mmap" <> help "Memory-map the input file instead of reading it into a buffer")

commands :: Parser Command
commands = hsubparser
  ( command "doctor" (withInfo (pure Doctor) "check the CLI is working")
    <> command "run" (withInfo (Run <$> inputFile <*> method <*> inputMode) "Process the input file")
  )

withInfo :: Parser a -> String -> ParserInfo a
withInfo p s = info (helper <*> p) (fullDesc  <> progDesc s)

parseArgs :: [String] -> ParserResult Args
parseArgs = execParserPure preferences parserInfo where
   parserInfo = withInfo argsParser "CLI title"
   preferences = prefs (disambiguate <> showHelpOnEmpty <> showHelpOnError)
