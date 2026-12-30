{-# LANGUAGE OverloadedStrings #-}
-- Adapted from Michael Snoyman's warp-static. See upstream/wai-app-static.LICENSE.
module App.Static (main, attach) where

import Control.Concurrent.Async (race_)
import Control.Concurrent.STM
import Data.List (isPrefixOf)
import Network.HTTP.Types (status503)
import Network.Wai (Middleware, responseLBS)
import System.Environment (getArgs, withArgs)
import WaiAppStatic.CmdLine (runCommandLine)
import Tilde.Console

attach :: IO (Middleware, Dispatch)
attach = do
    state <- newTVarIO (0 :: Integer, False)
    let gate app request respond = do
            blocked <- atomically $ do
                (n,b) <- readTVar state
                let count = n+1
                count `seq` writeTVar state (count,b)
                pure b
            if blocked
              then respond (responseLBS status503
                [("Content-Type","text/plain")] "maintenance\n")
              else app request respond
        mode b = atomically (modifyTVar' state (\(n,_) -> (n,b))) >> pure "ok"
        command ["status"] = do
            (n,b) <- readTVarIO state
            pure ("requests=" ++ show n ++ " maintenance=" ++ show b)
        command ["maintenance"] = mode True
        command ["resume"] = mode False
        command _ = invalid
    pure (gate, command)

main :: IO ()
main = do
    (gate, command) <- attach
    args <- getArgs
    let hostOpt s = "--host=" `isPrefixOf` s || s == "--host" || "-h" `isPrefixOf` s
        local = ["--host=127.0.0.1" | not (any hostOpt args)]
    withArgs (local ++ args) $
        race_
            (runCommandLine (const gate))
            (console "status | maintenance | resume" command)
