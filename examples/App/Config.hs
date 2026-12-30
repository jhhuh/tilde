module App.Config (main, service, heartbeat, command) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (race_)
import Control.Concurrent.STM
import Control.Monad (forever)
import Data.List (sort)
import System.IO (readFile')
import App.Support (pathArg)
import Tilde.Console
import Tilde.IO (throwErr)

data Config = Config String !Int
data Service = Service Config (Maybe Config) !Integer String
type Live = TVar Service

service :: IO Live
service = newTVarIO (Service (Config "ready" 1000) Nothing 0 "-")

-- Validate a complete candidate before touching shared state.
decode :: String -> Either String Config
decode input = case sort (map (break (== '=')) (lines input)) of
  [("intervalMs",'=':n), ("message",'=':msg)]
    | Just ms <- readBounded n
    , ms >= 100, ms <= 60000
    , not (null msg), length msg <= 80 ->
        Right (Config msg ms)
  _ -> Left
    "expected message (1..80 chars) and intervalMs (100..60000), once each"

describe :: Config -> String
describe (Config msg ms) = "message=" ++ show msg ++ " intervalMs=" ++ show ms

heartbeat :: Live -> IO Int
heartbeat ref = atomically $ do
  Service cfg@(Config msg ms) prev n _ <- readTVar ref
  writeTVar ref (Service cfg prev (n+1) msg)
  pure ms

command :: FilePath -> Live -> Dispatch
command path ref = \case
  ["status"] -> do
    Service cfg _ n lastMsg <- readTVarIO ref
    pure (describe cfg ++ " ticks=" ++ show n ++ " last=" ++ show lastMsg)
  ["validate"] -> describe <$> candidate
  ["reload"] -> do
    next <- candidate
    atomically $ modifyTVar' ref $ \(Service cfg _ n msg) ->
      Service next (Just cfg) n msg
    pure (describe next)
  ["restore"] -> do
    restored <- atomically $ do
      Service _ prev n msg <- readTVar ref
      case prev of
        Nothing -> pure Nothing
        Just cfg -> writeTVar ref (Service cfg Nothing n msg) >> pure prev
    maybe (throwErr "no previous configuration") (pure . describe) restored
  _ -> invalid
  where
    candidate = readFile' path >>= either throwErr pure . decode

main :: IO ()
main = do
  path <- pathArg "service.conf"
  ref <- service
  race_ (forever (heartbeat ref >>= threadDelay . (*1000))) $
    console ("Defaults active, candidate " ++ path ++ " | status | validate | reload | restore") (command path ref)
