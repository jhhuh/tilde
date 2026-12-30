{-# LANGUAGE AllowAmbiguousTypes, DataKinds, FunctionalDependencies #-}
-- | Typed interception of a function call. The caller chooses whether to
-- run the calculation directly or expose requests as a 'Client'.
module Tilde.Signal
  ( Channel (..), Probes (..), Handler, Call (..), around, pause, pauseAs, proceed ) where

import Data.Functor.Identity (Identity)
import Data.Proxy (Proxy (..))
import GHC.TypeLits (KnownSymbol, symbolVal)
import Tilde.Core (Client, send)

-- | Receive an argument and the original function, and supply its result.
type Handler m a b = a -> (a -> b) -> m b

proceed :: Applicative m => Handler m a b
proceed x f = pure (f x)

-- | A suspended call carries the types needed for a text-based decision.
data Call b where
  Enter :: (Channel tag a b, Show a, Read a, Show b, Read b)
        => String -> Proxy tag -> a -> (a -> b) -> Call b

-- | Use a type-level string as the display name.
pause :: (Channel name a b, KnownSymbol name, Show a, Read a, Show b, Read b)
      => Proxy name -> Handler (Client Call) a b
pause name = pauseAs (symbolVal name) name

-- | Emit a request with a display name. The tag determines the types even
-- when several channels share a label.
pauseAs :: (Channel tag a b, Show a, Read a, Show b, Read b)
        => String -> Proxy tag -> Handler (Client Call) a b
pauseAs label tag x f = send (Enter label tag x f)

-- | Each tag determines one input/output pair. Defining the tag alongside
-- the instance avoids an orphan. An empty instance is silent.
class Channel (tag :: k) a b | tag -> a b where
  intercept :: Proxy tag -> Handler (Client Call) a b
  intercept _ = proceed

-- | 'Identity' and 'IO' apply the original function directly.
-- A 'Client' of 'Call' delegates to the channel's 'intercept' method.
class Monad m => Probes m where
  route :: Channel tag a b => Proxy tag -> Handler m a b
  route _ = proceed

instance Probes Identity
instance Probes IO
instance Probes (Client Call) where
  route = intercept

-- | Select a channel by visible type application.
around :: forall tag a b m. (Channel tag a b, Probes m) => Handler m a b
around = route (Proxy @tag)
{-# INLINE around #-}
