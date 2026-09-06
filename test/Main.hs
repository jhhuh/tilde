module Main (main) where

import Check
import qualified CoreSpec
import qualified ReadSpec
import qualified LoopSpec
import qualified IOSpec

main :: IO ()
main = runTests (concat [CoreSpec.tests, ReadSpec.tests, LoopSpec.tests, IOSpec.tests])
