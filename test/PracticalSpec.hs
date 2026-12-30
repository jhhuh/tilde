module PracticalSpec (tests) where

import Data.List (isInfixOf)
import System.Directory
import System.FilePath
import System.IO.Temp (withSystemTempDirectory)
import qualified App.Config as C
import qualified App.Jobs as J
import qualified App.Log as L
import qualified App.Watch as W
import Tilde.Core (try)
import Check

tests :: [IO Bool]
tests =
  [ withSystemTempDirectory "logs" $ \dir -> do
      let file = dir </> "input"
      m <- L.monitor
      let cmd = L.command m . words
          readMore = L.poll file m
      readMore
      missing <- cmd "counts"
      writeFile file "one\nERR"
      readMore
      _ <- cmd "filter ERR"
      _ <- cmd "pause"
      appendFile file "OR\nignored\n"
      readMore
      before <- cmd "tail"
      _ <- cmd "resume"
      readMore
      after <- cmd "tail"
      total <- cmd "counts"
      writeFile file "ERR2\n"
      readMore
      rotated <- cmd "tail"
      check "missing log, fragment, pause, filter, resume, truncate"
        (True, "(empty)", "ERROR", "following lines=3 matched=1 filter=\"ERR\"", "ERROR\nERR2")
        ("warning:" `isInfixOf` missing,before,after,total,rotated)
  , withSystemTempDirectory "watch" $ \dir -> do
      w <- W.watch dir
      let cmd = W.command w . words
      createDirectory (dir </> "sub")
      writeFile (dir </> "sub/a") "a"
      createDirectoryLink dir (dir </> "cycle")
      W.refresh w
      initial <- cmd "list"
      appendFile (dir </> "sub/a") "more"
      _ <- cmd "refresh"
      _ <- cmd "exclude sub"
      excluded <- cmd "list"
      _ <- cmd "include sub"
      removeFile (dir </> "sub/a")
      W.refresh w
      events <- cmd "changes"
      bad <- try (cmd "exclude ../outside")
      check "recursive scan, symlink, modification, exclusions and removal"
        ("sub/a","(empty)","+ sub/a\n~ sub/a\n- sub/a\n+ sub/a\n- sub/a",Left "expected a path below the root")
        (initial, excluded, events, bad)
  , withSystemTempDirectory "local-only" $ \dir -> do
      w <- W.watch dir
      result <- try (W.command w [":shell"])
      check "the watcher API does not expose the terminal's nested shell"
        (Left "unknown command or arguments (try help)") result
  , withSystemTempDirectory "worker" $ \dir -> do
      let db = dir </> "queue.sqlite"
      a <- J.withWorker db $ \worker -> do
        let cmd = J.command worker . words
        _ <- cmd "pause"
        _ <- cmd "enqueue fail once"
        _ <- cmd "enqueue discard"
        J.tick worker
        initial <- cmd "inspect 1"
        _ <- cmd "cancel 2"
        failed <- cmd "step"
        _ <- cmd "retry 1"
        _ <- cmd "resume"
        J.tick worker
        bad <- try (cmd "cancel 1")
        check "pause, failure, retry and forbidden transition"
          ("1 queued attempts=0 \"fail once\" => -","1 failed attempts=1 \"fail once\" => transient",
           Left "missing job or invalid transition") (initial,failed,bad)
      b <- J.withWorker db $ \worker ->
        J.command worker ["list"] >>= check "SQLite commits survive reopening"
          "1 done attempts=2 \"fail once\" => 2\n2 cancelled attempts=0 \"discard\" => -"
      pure (a && b)
  , withSystemTempDirectory "ids" $ \dir -> J.withWorker (dir </> "queue") $ \worker -> do
      let cmd = J.command worker . words
      _ <- cmd "enqueue keep"
      bad <- try (cmd "cancel 18446744073709551617")
      job <- cmd "inspect 1"
      check "oversized integer cannot address another job" (True,True)
        (either (const True) (const False) bad,"queued" `isInfixOf` job)
  , withSystemTempDirectory "config" $ \dir -> do
      let path = dir </> "settings"
      ref <- C.service
      let cmd s = C.command path ref [s]
      start <- cmd "status"
      writeFile path "message=hello\nintervalMs=200\n"
      _ <- cmd "validate"
      same <- cmd "status"
      _ <- cmd "reload"
      period <- C.heartbeat ref
      before <- cmd "status"
      writeFile path "intervalMs=99\nmessage=bad\n"
      bad <- try (cmd "reload")
      after <- cmd "status"
      original <- cmd "restore"
      again <- try (cmd "restore")
      check "validation has no effect, failed reload preserves live and backup"
        (True,200,"message=\"hello\" intervalMs=200 ticks=1 last=\"hello\"",True,True,
         "message=\"ready\" intervalMs=1000",Left "no previous configuration")
        (start == same,period,before,either (const True) (const False) bad,after == before,original,again)
  ]
