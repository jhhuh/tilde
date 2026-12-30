module App.Log (main, monitor, poll, command) where

import Control.Concurrent.MVar
import Control.Exception (IOException, catch)
import qualified Data.ByteString.Char8 as B
import Data.List (isInfixOf)
import System.IO
import App.Support
import Tilde.Console

data Cursor = Cursor
  { offset :: !Integer, fragment :: !B.ByteString, needle :: String
  , total :: !Int, hits :: !Int, recent :: [String], paused :: Bool
  , problem :: Maybe String }

type Monitor = MVar Cursor

monitor :: IO Monitor
monitor = newMVar (Cursor 0 B.empty "" 0 0 [] False Nothing)

-- A bounded read each poll. Defer the final partial line until its newline.
poll :: FilePath -> Monitor -> IO ()
poll path ref = modifyMVar_ ref $ \s ->
  if paused s then pure s else
    catch (withBinaryFile path ReadMode (readChunk s)) $ \(e :: IOException) ->
      pure s { problem = Just (show e) }
  where
    readChunk s h = do
      size <- hFileSize h
      let (start, prefix) = if size < offset s then (0, B.empty) else (offset s, fragment s)
      hSeek h AbsoluteSeek start
      chunk <- B.hGet h 65536
      let input = prefix <> chunk
          (complete, rest) = B.breakEnd (== '\n') input
          ls = map B.unpack (B.lines complete)
          found = filter (isInfixOf (needle s)) ls
          history = take 20 (reverse found ++ recent s)
      length history `seq` pure s
        { offset = start + fromIntegral (B.length chunk), fragment = rest
        , total = total s + length ls, hits = hits s + length found
        , recent = history, problem = Nothing }

command :: Monitor -> Dispatch
command ref = \case
  ["counts"] -> do
    s <- readMVar ref
    pure $ unwords [if paused s then "paused" else "following",
      "lines=" ++ show (total s), "matched=" ++ show (hits s),
      "filter=" ++ show (needle s)] ++ maybe "" (" warning: " ++) (problem s)
  ["tail"] -> rows . reverse . recent <$> readMVar ref
  "filter":ws -> do
    modifyMVar_ ref $ \s ->
      pure s { needle = unwords ws, hits = 0, recent = [] }
    pure ("filter=" ++ show (unwords ws))
  ["pause"] -> set True "paused"
  ["resume"] -> set False "following"
  _ -> invalid
  where set b msg = modifyMVar_ ref (\s -> pure s { paused = b }) >> pure msg

main :: IO ()
main = do
  path <- pathArg "example.log"
  ref <- monitor
  poll path ref
  polling 200000 (poll path ref) $
    console ("Following " ++ path ++ " | counts | tail | filter [text] | pause | resume") (command ref)
