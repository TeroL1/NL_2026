import Control.Exception (IOException, bracketOnError, catch, evaluate)
import Data.Char (isSpace)
import Data.List (dropWhileEnd, foldl')
import System.Directory (canonicalizePath, removeFile, renameFile)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.FilePath (takeDirectory)
import System.IO

splitTabs :: String -> [String]
splitTabs text = case break (== '\t') text of
  (field, []) -> [field]
  (field, _ : rest) -> field : splitTabs rest

data Summary = Summary [Int] [(Int, Int)] Int

analyse :: Int -> [(Int, String)] -> Summary
analyse width = foldl' step (Summary (replicate width 0) [] 0)
  where
    step (Summary counts bad good) (lineNumber, row)
      | length fields /= width = Summary counts ((lineNumber, length fields) : bad) good
      | otherwise = Summary (zipWith (+) counts missing) bad (good + 1)
      where
        fields = splitTabs row
        missing = map (\field -> if all isSpace field then 1 else 0) fields

makeReport :: [String] -> Summary -> String
makeReport header (Summary counts bad good) = unlines $
  ["Корректных строк: " ++ show good,
   "Строк неверной длины: " ++ show (length bad),
   "Столбец\tПустых полей"]
  ++ zipWith (\name count -> name ++ "\t" ++ show count) header counts
  ++ map (\(n, count) -> "Строка " ++ show n ++ ": полей " ++ show count
             ++ ", ожидалось " ++ show (length header)) (reverse bad)

readUtf8 :: FilePath -> IO String
readUtf8 path = withFile path ReadMode $ \handle -> do
  hSetEncoding handle utf8
  text <- hGetContents handle
  _ <- evaluate (length text)
  pure text

writeUtf8 :: FilePath -> String -> IO ()
writeUtf8 path text = bracketOnError
  (openTempFile (takeDirectory path) ".tsv-report-")
  (\(temporary, handle) -> do
      hClose handle `catch` ignoreIO
      removeFile temporary `catch` ignoreIO)
  (\(temporary, handle) -> do
      hSetEncoding handle utf8
      hPutStr handle text
      hClose handle
      renameFile temporary path)
  where
    ignoreIO :: IOException -> IO ()
    ignoreIO _ = pure ()

run :: FilePath -> FilePath -> IO ()
run source destination = do
  inputPath <- canonicalizePath source
  outputPath <- canonicalizePath destination
  if inputPath == outputPath then ioError (userError "вход и отчёт должны различаться")
    else pure ()
  text <- readUtf8 source
  let rows = map (dropWhileEnd (== '\r')) (lines text)
  case rows of
    [] -> ioError (userError "пустой файл: нет заголовка TSV")
    first : rest -> do
      let header = splitTabs first
      if any (all isSpace) header then ioError (userError "пустое имя столбца")
        else pure ()
      let report = makeReport header (analyse (length header) (zip [2..] rest))
      writeUtf8 destination report
      putStr report
      putStrLn ("Отчёт: " ++ destination)

main :: IO ()
main = action `catch` onError
  where
    action = do
      args <- getArgs
      case args of
        ["--help"] -> putStrLn "Запуск: runghc tsv_empty.hs таблица.tsv отчёт.txt"
        [source, destination] -> run source destination
        _ -> ioError (userError "нужны входной TSV и путь к отчёту")
    onError :: IOException -> IO ()
    onError err = hPutStrLn stderr ("Ошибка: " ++ show err) >> exitFailure
