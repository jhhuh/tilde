-- | The core vocabulary: interfaces, clients, ambient servers, endpoints.
module Tilde.Core
  ( Client (..), send, Interp (..), run
  , (:+:) (..)
  , Some (..), Resp (..)
  , Err, Try (..), SubmitFailure (..)
  , Response (..)
  , Endpoint (..), local, restrict
  ) where

-- | A program over an interface: the freer monad. Every step exposes a continuation to a scheduler.
data Client cmd a where
  Pure :: a -> Client cmd a
  Step :: cmd r -> (r -> Client cmd a) -> Client cmd a

instance Functor (Client cmd) where
  fmap f (Pure a)   = Pure (f a)
  fmap f (Step c k) = Step c (fmap f . k)

instance Applicative (Client cmd) where
  pure = Pure
  mf <*> ma = mf >>= \f -> fmap f ma

instance Monad (Client cmd) where
  Pure a   >>= f = f a
  Step c k >>= f = Step c (\r -> k r >>= f)

send :: cmd r -> Client cmd r
send c = Step c Pure

-- | An ambient server: the monad we are in knows how to answer @cmd@.
class Monad m => Interp cmd m where
  interp :: cmd r -> m r

-- | Pairing a client with the ambient server is a fold.
run :: Interp cmd m => Client cmd a -> m a
run (Pure a)   = pure a
run (Step c k) = interp c >>= run . k

-- | Sum of interfaces (à la carte).
data (f :+: g) r = InL (f r) | InR (g r)
infixr 5 :+:

instance (Interp f m, Interp g m) => Interp (f :+: g) m where
  interp (InL f) = interp f
  interp (InR g) = interp g

-- | A command before it is answered: response type hidden.
data Some cmd = forall r. Some (cmd r)

-- | A command after it is answered: paired with its response.
data Resp cmd = forall r. Resp (cmd r) r

type Err = String

-- | Let a command report failure as a value so the session can continue.
class Monad m => Try m where
  try :: m a -> m (Either Err a)

-- | Command diagnostics cannot be mistaken for a lifecycle event.
data SubmitFailure = CommandError Err | ServerExited
  deriving (Eq, Show)

-- | What the frontend reports for one unit of input.
data Response i a
  = Answer a
  | Unparsed [i]
  | Failed Err
  | Bye
  deriving (Eq, Show, Functor)

-- | A handle to a running server of @cmd@, usable from @n@.
-- The tag alone gives no lifetime guarantee. See Region in Tilde.Quake.
newtype Endpoint s cmd n = Endpoint { submit :: forall r. cmd r -> n (Either SubmitFailure r) }

-- | The frontend *is* the server: submit is just interp under try.
local :: (Interp cmd m, Try m) => Endpoint s cmd m
local = Endpoint (fmap (either (Left . CommandError) Right) . try . interp)

-- | Expose a sub-vocabulary through an existing endpoint.
restrict :: (forall r. c' r -> c r) -> Endpoint s c n -> Endpoint s c' n
restrict inj (Endpoint f) = Endpoint (f . inj)
