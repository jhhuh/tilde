{-# LANGUAGE OverloadedStrings #-}
module App.Jobs (main, withWorker, tick, command) where

import Control.Concurrent.MVar
import Control.Exception (bracket)
import Control.Monad (unless, void)
import Data.Int (Int64)
import Database.SQLite.Simple
import App.Support
import Tilde.Console
import Tilde.IO (throwErr)

-- One connection owner. Pause waits for any current transaction to finish.
data Worker = Worker Connection (MVar Bool)

withWorker :: FilePath -> (Worker -> IO a) -> IO a
withWorker path use = bracket (open path) close $ \db -> do
  execute_ db "CREATE TABLE IF NOT EXISTS jobs (id INTEGER PRIMARY KEY, payload TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'queued', attempts INTEGER NOT NULL DEFAULT 0, result TEXT NOT NULL DEFAULT '-')"
  Worker db <$> newMVar False >>= use

type Job = (Int64, String, String, Int, String)

format :: Job -> String
format (i,msg,state,n,result) = unwords [show i, state, "attempts=" ++ show n, show msg, "=>", result]

-- The real work is a database-only word count. A first attempt whose first
-- word is "fail" simulates a transient failure, persisted for explicit retry.
process :: Connection -> IO String
process db = withTransaction db $ do
  queue <- query_ db "SELECT id,payload,status,attempts,result FROM jobs WHERE status='queued' ORDER BY id LIMIT 1" :: IO [Job]
  case queue of
    [] -> pure "idle"
    (i,msg,_,n,_):_ -> do
      let failing = take 1 (words msg) == ["fail"] && n == 0
          (state,result) = if failing
            then ("failed","transient")
            else ("done",show (length (words msg)))
      execute db
        "UPDATE jobs SET status=?, result=?, attempts=attempts+1 WHERE id=?"
        (state :: String,result,i)
      pure (format (i,msg,state,n+1,result))

tick :: Worker -> IO ()
tick (Worker db lock) = withMVar lock $ \paused -> unless paused (void (process db))

command :: Worker -> Dispatch
command (Worker db lock) ws = case ws of
  ["pause"] -> set True "paused"
  ["resume"] -> set False "running"
  _ -> withMVar lock $ \paused -> case ws of
    ["step"] | paused -> process db
             | otherwise -> throwErr "pause before stepping"
    ["list"] -> rows . map format <$> query_ db "SELECT id,payload,status,attempts,result FROM jobs ORDER BY id"
    ["inspect",arg] | Just i <- readBounded @Int64 arg -> do
      jobs <- query db "SELECT id,payload,status,attempts,result FROM jobs WHERE id=?" (Only i)
      case jobs of
        [job] -> pure (format job)
        _ -> throwErr "no such job"
    "enqueue":msg | not (null msg) -> withTransaction db $ do
      execute db "INSERT INTO jobs(payload) VALUES (?)" (Only (unwords msg))
      ("queued " ++) . show <$> lastInsertRowId db
    [op,arg] | Just i <- readBounded @Int64 arg, op `elem` ["retry","cancel"] ->
      withTransaction db $ do
        let sql = if op == "retry"
              then "UPDATE jobs SET status='queued',result='-' \
                   \WHERE id=? AND status='failed'"
              else "UPDATE jobs SET status='cancelled' \
                   \WHERE id=? AND status='queued'"
        execute db sql (Only i)
        changed <- changes db
        unless (changed == 1) (throwErr "missing job or invalid transition")
        pure "ok"
    _ -> invalid
  where set b msg = modifyMVar_ lock (const (pure b)) >> pure msg

main :: IO ()
main = do
  path <- pathArg "jobs.sqlite"
  withWorker path $ \worker ->
    polling 500000 (tick worker) $
      console ("Worker " ++ path ++ " | enqueue TEXT | list | inspect ID | retry ID | cancel ID | pause | step | resume") (command worker)
