{-# OPTIONS_GHC -Wno-orphans #-}
module CoreSpec (tests) where

import Control.Monad.State
import Check
import Tilde.Core

data Counter r where
  Inc :: Counter ()
  Get :: Counter Int

instance Interp Counter (State Int) where
  interp Inc = modify (+ 1)
  interp Get = get

data Log r where
  Note :: String -> Log ()

instance Interp Log (State Int) where
  interp (Note _) = pure ()

instance Try (State Int) where
  try = fmap Right

prog :: Client Counter Int
prog = send Inc >> send Inc >> send Get

mixed :: Client (Counter :+: Log) Int
mixed = send (InL Inc) >> send (InR (Note "hi")) >> send (InL Get)

tests :: [IO Bool]
tests =
  [ check "run folds a client into the ambient server" 2 (evalState (run prog :: State Int Int) 0)
  , check "sum of interfaces interprets both summands" 1 (evalState (run mixed :: State Int Int) 0)
  , check "local endpoint answers through try" (Right 3) (evalState (submit (local :: Endpoint () Counter (State Int)) Get) 3)
  , check "restrict routes a sub-vocabulary through inject" (Right 5)
      (evalState (submit (restrict (\Get' -> Get) (local :: Endpoint () Counter (State Int))) Get') 5)
  , let answer :: Int -> Endpoint () Sub (State Int)
        answer n = fromHandler (\Get' -> pure n)
    in check "two handlers can answer the same command without an Interp instance"
         (Right 3,Right 8)
         (evalState ((,) <$> submit (answer 3) Get' <*> submit (answer 8) Get') 0)
  , let ep = local :: Endpoint () Counter (State Int)
    in check "one ambient instance and one local endpoint, two independent states"
         (Right 1,Right 0) (evalState (submit ep Inc >> submit ep Get) 0,evalState (submit ep Get) 0)
  , check "Response is a functor" (Answer 2 :: Response () Int) (fmap (+ 1) (Answer 1))
  ]

data Sub r where
  Get' :: Sub Int
