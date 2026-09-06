module Main (main) where

import Check
import qualified CoreSpec

main :: IO ()
main = runTests (concat [CoreSpec.tests])
