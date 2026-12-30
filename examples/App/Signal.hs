{-# LANGUAGE AllowAmbiguousTypes, DataKinds, FunctionalDependencies #-}
-- | A worker can hand a function call to the console. The handler may itself
-- emit calls, and either a single site or the whole program can opt out.
module App.Signal
  ( Channel (..), Probes (..), Handler, around, pause, Call, describe
  , Body (..), impulse, velocity, plainVelocity
  , Action (..), choose, main
  ) where

import App.Console (console, invalid, rows)
import App.Signal.Queue
import Control.Concurrent.Async (link, wait, waitSTM, withAsync)
import Control.Concurrent.STM (atomically, check, orElse)
import Control.Exception (finally)
import Data.Functor.Identity (Identity, runIdentity)
import Data.Proxy (Proxy (..))
import GHC.TypeLits (KnownSymbol, Symbol, symbolVal)
import Tilde.Core (Client, send)
import Tilde.IO (throwErr)
import System.Environment (getArgs)
import System.Exit (die)
import Text.Read (readMaybe)

type Handler m a b = a -> (a -> b) -> m b

proceed :: Applicative m => Handler m a b
proceed x f = pure (f x)

-- Only live sites need a textual representation.
data Call b where
  Enter :: (Channel name a b, KnownSymbol name, Show a, Read a, Show b, Read b)
        => Proxy name -> a -> (a -> b) -> Call b

pause :: (Channel name a b, KnownSymbol name, Show a, Read a, Show b, Read b)
      => Proxy name -> Handler (Client Call) a b
pause name x f = send (Enter name x f)

-- Each name determines one input/output pair. An empty instance is silent.
class Channel (name :: Symbol) a b | name -> a b where
  intercept :: Proxy name -> Handler (Client Call) a b
  intercept _ = proceed

-- Select the interpretation at the call to the whole calculation.
class Monad m => Probes m where
  route :: Channel name a b => Proxy name -> Handler m a b
  route _ = proceed

instance Probes Identity
instance Probes IO
instance Probes (Client Call) where
  route = intercept

around :: forall name a b m. (Channel name a b, Probes m) => Handler m a b
around = route (Proxy @name)
{-# INLINE around #-}

instance Channel "physics.impulse" Int Double where
  intercept = pause

instance Channel "physics.velocity" Double Double

instance Channel "accept" String Bool where
  intercept = pause

-- The application exposes only the counter. Editing it retains the multiplier.
data Body = Body { steps :: Int, multiplier :: Double }

impulse :: Body -> Double
impulse body = multiplier body * fromIntegral (steps body)

velocity :: Probes m => Body -> m Double
velocity body = do
  delta <- around @"physics.impulse" (steps body)
    (\n -> impulse body { steps = n })
  around @"physics.velocity" delta (10 +)
{-# INLINE velocity #-}

plainVelocity :: Body -> Double
plainVelocity = runIdentity . velocity
{-# INLINE plainVelocity #-}

describe :: Call b -> String
describe (Enter name x _) = symbolVal name ++ " " ++ show x

data Action = Run | Apply String | Return String | Consult String

-- The child can use the same channel or a different result type. The parent
-- decides how to use the child's answer before returning to its own caller.
choose :: Action -> Decision Call
choose action (Enter (_ :: Proxy name) x f) = case action of
  Run -> Right (proceed x f)
  Apply value -> (\v -> proceed v f) <$> parse "input" value
  Return value -> pure <$> parse "output" value
  Consult value -> do
    proposed <- parse "input" value
    pure $ do
      candidate <- around @name proposed f
      accept <- around @"accept" (show candidate) (const True)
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
