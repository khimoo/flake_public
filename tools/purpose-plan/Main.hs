module Main where

import Control.Monad (forM, forM_, unless)
import Data.List (intercalate)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import qualified Data.Text as T
import Purposes
import Purposes.JSON (jsonArray, jsonCall, jsonFacts, jsonLocation, jsonObject, jsonString, jsonUnsafe)
import Purposes.Project (loadProject, projectParsed, projectRules, readSource)
import System.Environment (getArgs)
import System.Exit (die)
import System.IO (hSetEncoding, stderr, stdout, utf8)

-- Reads the sources given as --source NAME FILE (lib.sourceArguments of the purposes flake),
-- grounds every rule reachable from the rules without parameters and prints one JSON line per
-- ground call. A parameterized rule exists only through its calls.
main :: IO ()
main = do
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  named <- getArgs >>= either die pure . sourceArguments
  sources <- forM named $ \(name, file) -> readSource name file >>= checked
  project <- checked (loadProject sources)
  let rules = projectRules project
  roots <- fmap concat $ forM (ruleNames (projectParsed project)) $ \name -> do
    let call = Call name []
    case instantiate rules (Query [] [call] mempty) of
      Right _ -> pure [call]
      Left (ArityMismatch {}) -> pure []
      Left err -> die (show err)
  grounded <- checked (instantiate rules (Query [] roots mempty))
  let nodes = groundedNodes grounded
      connection = relation grounded
      at (Call name _) = maybe "" renderLocation (ruleLocation rules name)
  forM_ roots $ \root -> do
    purposes <- checked (selectPurposes grounded [root])
    let collisions = conflicts (lower connection purposes)
    unless (null collisions) $
      die (at root ++ ": " ++ key root ++ ": conflicting requirements for " ++ unwords (map (T.unpack . pathText . fst) collisions))
  forM_ (M.toAscList nodes) $ \(call@(Call name _), node) -> do
    unless (S.null (requirementAssumptions (nodeFacts node))) $
      die (at call ++ ": " ++ key call ++ ": assumptions are unsupported, use needs for machine facts")
    putStrLn $ jsonObject
      [ ("call", jsonString (key call))
      , ("rule", jsonCall call)
      , ("location", maybe "null" jsonLocation (ruleLocation rules name))
      , ("calls", jsonArray (jsonString . key) (nodeCalls node))
      , ("facts", jsonFacts (nodeFacts node))
      , ("leaves", jsonFacts (nodeLeaves node))
      , ("unsafe", jsonUnsafe (nodeFacts node))
      ]
  where
    checked :: Show e => Either e a -> IO a
    checked = either (die . show) pure

sourceArguments :: [String] -> Either String [(FilePath, FilePath)]
sourceArguments [] = Right []
sourceArguments ("--source" : name : file : rest) = ((name, file) :) <$> sourceArguments rest
sourceArguments _ = Left "usage: purpose-plan (--source NAME FILE)..."

-- The DSL spelling of a ground call: the bare name, or the name with its arguments.
key :: Call Value -> String
key (Call name []) = T.unpack (nameText name)
key (Call name arguments) = T.unpack (nameText name) ++ "(" ++ intercalate ", " (map literal arguments) ++ ")"
  where
    literal (Text value) = jsonString value
    literal (Number value) = show value
    literal (Boolean value) = if value then "true" else "false"
    literal (Package reference) = T.unpack (pathText reference)
    literal (List items) = "[" ++ intercalate ", " (map literal items) ++ "]"
