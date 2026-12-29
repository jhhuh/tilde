module Check (check, runTests) where

import Control.Monad (unless)
import System.Exit (exitFailure)
import System.Timeout (timeout)

check :: (Eq a, Show a) => String -> a -> a -> IO Bool
check name expected actual
  | expected == actual = putStrLn ("ok   " ++ name) >> pure True
  | otherwise = do
      putStrLn ("FAIL " ++ name)
      putStrLn ("  expected: " ++ show expected)
      putStrLn ("  actual:   " ++ show actual)
      pure False

runTests :: [IO Bool] -> IO ()
runTests ts = do
  results <- mapM bounded ts
  putStrLn (show (length (filter id results)) ++ "/" ++ show (length results) ++ " passed")
  unless (and results) exitFailure
  where
    bounded t = timeout 10000000 t >>= maybe (putStrLn "FAIL test timed out" >> pure False) pure
