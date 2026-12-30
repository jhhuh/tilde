module App.Signal
  ( Impulse, Velocity, Body (..), impulse, velocity, plainVelocity
  , Action (..), choose, describe, main
  ) where

import App.Support (rows)
import Control.Concurrent.Async (link, wait, waitSTM, withAsync)
import Control.Concurrent.STM (atomically, check, orElse)
import Control.Exception (finally)
import Data.Functor.Identity (runIdentity)
import Data.Proxy (Proxy)
import System.Environment (getArgs)
import System.Exit (die)
import Text.Read (readMaybe)
import Tilde.Console (console, invalid)
import Tilde.IO (throwErr)
import Tilde.Signal
import Tilde.Signal.Queue

data Impulse
data Velocity
data Accept

instance Channel Impulse Int Double where
  intercept = pauseAs "physics.impulse"

instance Channel Velocity Double Double

instance Channel Accept String Bool where
  intercept = pauseAs "accept"

-- The application exposes only the counter. Editing it retains the multiplier.
data Body = Body { steps :: Int, multiplier :: Double }

impulse :: Body -> Double
impulse body = multiplier body * fromIntegral (steps body)

velocity :: Probes m => Body -> m Double
velocity body = do
  delta <- around @Impulse (steps body)
    (\n -> impulse body { steps = n })
  around @Velocity delta (10 +)
{-# INLINE velocity #-}

-- The explicit lambda lets GHC inline this even when passed as a function.
plainVelocity :: Body -> Double
plainVelocity = \body -> runIdentity (velocity body)
{-# INLINE plainVelocity #-}

describe :: Call b -> String
describe (Enter label _ x _) = label ++ " " ++ show x

data Action = Run | Apply String | Return String | Consult String

-- The child can use the same channel or a different result type. The parent
-- decides how to use the child's answer before returning to its own caller.
choose :: Action -> Decision Call
choose action (Enter _ (_ :: Proxy tag) x f) = case action of
  Run -> Right (proceed x f)
  Apply value -> (\v -> proceed v f) <$> parse "input" value
  Return value -> pure <$> parse "output" value
  Consult value -> do
    proposed <- parse "input" value
    pure $ do
      candidate <- around @tag proposed f
      accept <- around @Accept (show candidate) (const True)
      pure (if accept then candidate else f x)
  where
    parse :: Read a => String -> String -> Either String a
    parse kind value = maybe (Left ("invalid " ++ kind)) Right (readMaybe value)

pending :: Queue Call -> IO String
pending q = do
  entries <- atomically (snapshot q describe)
  pure $ rows ["#" ++ show i ++ " " ++ name ++ " " ++ text | (i,name,text) <- entries]

dispatch :: Queue Call -> [String] -> IO String
dispatch q = \case
  ["pending"] -> pending q
  ["next"] -> atomically (awaitFront q) >>= \case
    Nothing -> pure "finished"
    Just _ -> pending q
  ["run",i] -> answer i Run
  ["apply",i,x] -> answer i (Apply x)
  ["return",i,x] -> answer i (Return x)
  ["consult",i,x] -> answer i (Consult x)
  _ -> invalid
  where
    answer raw action = case readMaybe raw of
      Nothing -> invalid
      Just i -> decide q i (choose action) >>= either throwErr (const (pure "ok"))

main :: IO ()
main = getArgs >>= \case
  ["plain"] -> print (plainVelocity a, plainVelocity b)
  [] -> interactive
  _ -> die "usage: signal-console [plain]"
  where
    a = Body 3 2
    b = Body 3 4
    interactive = do
      q <- newQueue
      -- Order the first two publications for a repeatable example. A worker
      -- with all its sites disabled can also complete without publishing.
      let start name body use = withAsync (drive q name (velocity body)) $ \worker -> do
            link worker
            let published = snapshot q (const ()) >>= check . any (\(_,who,_) -> who == name)
            atomically (published `orElse` (() <$ waitSTM worker))
            use worker
      start "A" a $ \wa -> start "B" b $ \wb -> do
        atomically (awaitFront q) >>= \case
          Nothing -> pure ()
          Just _ -> do
            pending q >>= putStrLn
            console "pending | next | run ID | apply ID INPUT | return ID OUTPUT | consult ID INPUT" (dispatch q)
              `finally` close q
        answers <- (,) <$> wait wa <*> wait wb
        putStrLn ("velocities (A,B) = " ++ show answers)
