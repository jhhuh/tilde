{-# LANGUAGE OverloadedStrings #-}
module HttpSpec (tests) where

import Control.Concurrent.Async (concurrently, replicateConcurrently)
import qualified Data.ByteString.Lazy as L
import Network.HTTP.Client
import Network.HTTP.Types.Status (statusCode)
import Network.Wai.Application.Static
import Network.Wai.Handler.Warp (testWithApplication)
import System.FilePath
import System.IO.Temp (withSystemTempDirectory)
import qualified App.Scotty as Scotty
import qualified App.Static as Static
import Tilde.Core (try)
import Check

fetch :: Manager -> Int -> String -> IO (Int,L.ByteString)
fetch manager portNumber pathName = do
  req <- parseRequest ("http://127.0.0.1:" ++ show portNumber ++ pathName)
  res <- httpLbs req { redirectCount = 0 } manager
  pure (statusCode (responseStatus res),responseBody res)

tests :: [IO Bool]
tests =
  [ withSystemTempDirectory "root" $ \dir -> do
      writeFile (dir </> "hello.txt") "hello"
      (gate,cmd) <- Static.attach
      manager <- newManager (managerSetProxy noProxy defaultManagerSettings)
      testWithApplication (pure (gate (staticApp (defaultFileServerSettings dir)))) $ \p -> do
        let getFile = fetch manager p "/hello.txt"
        clients <- replicateConcurrently 8 getFile
        _ <- cmd ["maintenance"]
        blocked <- getFile
        _ <- cmd ["resume"]
        restored <- getFile
        status <- cmd ["status"]
        check "static middleware counts parallel clients and maintenance; real file restored"
          (replicate 8 (200,"hello"),(503,"maintenance\n"),(200,"hello"),"requests=10 maintenance=False")
          (clients,blocked,restored,status)
  , do (app,cmd) <- Scotty.attach
       manager <- newManager (managerSetProxy noProxy defaultManagerSettings)
       testWithApplication (pure app) $ \p -> do
         _ <- cmd ["set","5"]
         let request = fetch manager p
         (clients,_) <- concurrently (replicateConcurrently 8 (request "/plustwo"))
                                     (replicateConcurrently 8 (cmd ["add","3"]))
         one <- request "/plusone"
         bad <- try (cmd ["set","x"])
         counter <- cmd ["status"]
         remote <- request "/"
         check "Scotty redirects, atomic increments from both sides, invalid set"
           (replicate 9 302,True,"46",(200,"46"))
           (map fst (one:clients),either (const True) (const False) bad,counter,remote)
  ]
