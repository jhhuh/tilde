module App.Watch (main, watch, refresh, command) where

import Control.Concurrent.MVar
import Control.Exception (IOException, catch)
import Control.Monad (forM)
import Data.List (sort)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Time (UTCTime)
import System.Directory
import System.FilePath
import App.Shell (shell)
import App.Support
import Tilde.Console
import Tilde.IO (throwErr)

type Index = M.Map FilePath (UTCTime, Integer)
data Snapshot = Snapshot Index (S.Set FilePath) [String] (Maybe String)
data Watch = Watch FilePath (MVar Snapshot)

scan :: FilePath -> S.Set FilePath -> IO Index
scan root excluded = M.fromList <$> walk ""
  where
    walk dir = do
      names <- sort <$> listDirectory (root </> dir)
      fmap concat $ forM names $ \name -> do
        let rel = dir </> name
            path = root </> rel
        if S.member rel excluded then pure [] else do
          link <- pathIsSymbolicLink path
          folder <- doesDirectoryExist path
          if link then pure [] else if folder then walk rel else do
            stamp <- getModificationTime path
            size <- getFileSize path
            pure [(rel, (stamp, size))]

watch :: FilePath -> IO Watch
watch root = do
  initial <- scan root S.empty
  Watch root <$> newMVar (Snapshot initial S.empty [] Nothing)

-- Publish a complete scan or preserve the previous snapshot on IO failure.
rescan :: Watch -> (S.Set FilePath -> S.Set FilePath) -> IO String
rescan (Watch root ref) update = modifyMVar ref $ \(Snapshot old excluded history _) -> do
  let omit = update excluded
  new <- scan root omit
  let events = [ "+ " ++ p | p <- M.keys (new M.\\ old) ] ++
               [ "~ " ++ p | (p,x) <- M.toList (M.intersection new old), M.lookup p old /= Just x ] ++
               [ "- " ++ p | p <- M.keys (old M.\\ new) ]
      journal = take 50 (reverse events ++ history)
      summary = case M.size new of
        1 -> "1 file"
        n -> show n ++ " files"
  length journal `seq` pure (Snapshot new omit journal Nothing, summary)

refresh :: Watch -> IO ()
refresh w@(Watch _ ref) = catch (rescan w id >> pure ()) $ \(e :: IOException) ->
  modifyMVar_ ref $ \(Snapshot idx omit events _) -> pure (Snapshot idx omit events (Just (show e)))

command :: Watch -> Dispatch
command w@(Watch _ ref) = \case
  ["list"] -> do
    Snapshot idx _ _ _ <- readMVar ref
    pure (rows (M.keys idx))
  ["changes"] -> do
    Snapshot _ _ events err <- readMVar ref
    pure (rows (reverse events ++ maybe [] (\e -> ["warning: " ++ e]) err))
  ["refresh"] -> rescan w id
  op:ws | op `elem` ["exclude","include"], not (null ws) -> do
    let p = normalise (unwords ws)
        edit = if op == "exclude" then S.insert else S.delete
    if isAbsolute p || ".." `elem` splitDirectories p || p == "."
      then throwErr "expected a path below the root"
      else rescan w (edit (dropTrailingPathSeparator p))
  ["excluded"] -> do
    Snapshot _ omit _ _ <- readMVar ref
    pure (rows (S.toList omit))
  _ -> invalid

main :: IO ()
main = do
  path <- pathArg "."
  w <- watch path
  let usage = "Watching " ++ path ++ " | list | changes | refresh" ++
              " | exclude PATH | include PATH | excluded | :shell"
  let dispatch [":shell"] = shell path >> rescan w id
      dispatch ws = command w ws
  polling 500000 (refresh w) $
    console usage dispatch
