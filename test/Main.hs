module Main (main) where

import Check
import qualified CoreSpec
import qualified ReadSpec

main :: IO ()
main = runTests (concat [CoreSpec.tests, ReadSpec.tests])
