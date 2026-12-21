import { fastbuffer } from "@kit.ArkTS";
import { webview } from "@kit.ArkWeb";
import { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import { ensureDirectoryExist, listFilesUnderDir, readArrayBufferConcurrent, saveHybrid } from "../../../../catstypicalframework/utils/storage";
import { adBlockExceptions } from "../settings";
import { UIContext } from "@kit.ArkUI";

/**
 * Built-in rule list bundled with the app: the community list
 * https://github.com/045200/ad-filter (uBlock Origin format, ~79k rules,
 * refreshed every 12h upstream). Copied into filesDir/easylist on first run so
 * the native AdsBlockManager has rules even before the user adds any.
 */
const BUILTIN_RULES_RAWFILE: string = 'adblock/china.txt';
const BUILTIN_RULES_NAME: string = 'builtin-china.txt';

/**
 * Apply ad blocker exceptions.
 */
export function applyAdBlockerExceptions() {
  try {
    webview.AdsBlockManager.clearAdsBlockDisallowedList();
    const array = Array.from(adBlockExceptions());
    webview.AdsBlockManager.addAdsBlockDisallowedList(array);
    meow(`webview.AdsBlockManager.addAdsBlockDisallowedList(adBlockExceptions()); success: [${array.join(', ')}]`, 'applyAdBlockerExceptions', meowLevel.INFO);
  } catch (e) {
    meow(`webview.AdsBlockManager.addAdsBlockDisallowedList(adBlockExceptions()); failed: ${e}`, 'applyAdBlockerExceptions', meowLevel.ERROR);
  }
}

/**
 * Copies the bundled rule list into filesDir/easylist when the directory is
 * still empty (first run after an update, or a fresh install). Never touches
 * user-added rule files: the copy only happens when the folder has none.
 *
 * @param filesDir The filesDir.
 */
async function copyBuiltinRulesIfNeeded(filesDir: string): Promise<void> {
  const dir = filesDir + '/easylist';
  await ensureDirectoryExist(dir);
  const existing = await listFilesUnderDir(dir);
  if (existing && existing.length > 0) {
    return; // user rules already present; leave them alone
  }
  try {
    const context = UIContext.getLastFocusedUIContext()?.getHostContext();
    if (!context) return;
    const bytes = context.resourceManager.getRawFileContentSync(BUILTIN_RULES_RAWFILE);
    await saveHybrid(dir + '/' + BUILTIN_RULES_NAME, fastbuffer.from(bytes).toString());
    meow(`Builtin ad rules copied to ${dir}/${BUILTIN_RULES_NAME}`, 'applyEasyList');
  } catch (e) {
    meow(`Builtin ad rules copy failed: ${e}`, 'applyEasyList', meowLevel.ERROR);
  }
}

/**
 * Apply all files of EasyList rules in directory of filesDir/easylist.
 *
 * @param filesDir The filesDir.
 * @param tempDir The tempDir.
 */
export async function applyEasyListFromDisk() {
  const context = UIContext.getLastFocusedUIContext()?.getHostContext();
  if (!context) return;

  await copyBuiltinRulesIfNeeded(context.filesDir);

  const filePath = await combineEasyListToDisk(context.filesDir, context.tempDir);

  if (filePath === undefined) {
    return;
  }

  try {
    webview.AdsBlockManager.setAdsBlockRules(filePath, true);
  } catch (e) {
    meow(`webview.AdsBlockManager.setAdsBlockRules("${filePath}", true); Failed: ${e}`, 'applyEasyList', meowLevel.ERROR);
  }
}

/**
 * Combine all EasyList rule files into one, deduplicate, and save to disk.
 * Reads files concurrently, sorts filenames, and removes duplicate rules.
 * Finally logs how many lines were kept and how many duplicates were dropped.
 *
 * @param filesDir - base directory for the easylist folder (filesDir + '/easylist')
 * @param tempDir  - temp directory for the output file (tempDir + '/easylist.txt')
 * @returns the path of the combined file
 * @author DeepSeek Web @ May 27 2026
 */
async function combineEasyListToDisk(filesDir: string, tempDir: string) {
  // 1. Get the list of rule files, sorted for a predictable merge order
  const lists = await listFilesUnderDir(filesDir + '/easylist') || [];
  lists.sort(); // consistent ordering
  let allLines: string[] = [];

  // Read all lines.
  if (lists.length === 0) {
    // No files of easyLists.
    // Do nothing.
  } else {
    // 2. Read all files concurrently – much faster than reading one by one
    const contents = await Promise.all(
      lists.map(async (file) => {
        const fullPath = filesDir + '/easylist/' + file;
        try {
          const paraBuf = await readArrayBufferConcurrent(fullPath);
          if (!paraBuf) return '';
          return fastbuffer.from(paraBuf).toString();
        } catch (e) {
          meow(`Failed to read [${file}]: ${e}`, 'applyEasyList', meowLevel.ERROR);
          return '';
        }
      })
    );
    // 3. Split combined content into individual lines
    allLines = contents.filter(text => text !== '').join('\n').split('\n');
  }

  // 4. Deduplicate lines, preserving metadata (comments/headers)
  const seen = new Set<string>();
  const deduplicatedLines: string[] = [];

  for (const line of allLines) {
    // Always keep comment/header lines and empty lines – they aren't rules
    if (line.startsWith('!') || line.trim() === '') {
      deduplicatedLines.push(line);
      continue;
    }

    // For actual filter rules, keep the first occurrence and skip duplicates
    if (!seen.has(line)) {
      seen.add(line);
      deduplicatedLines.push(line);
    }
  }

  // 5. Save the clean, deduplicated list
  const combined = deduplicatedLines.join('\n');
  const filePath = tempDir + '/easylist.txt';
  await saveHybrid(filePath, combined);

  // 6. Report the grooming results
  const totalLines = allLines.length;
  const savedLines = deduplicatedLines.length;
  const droppedLines = totalLines - savedLines;
  meow(
    `Saved easylist to ${filePath}! ` +
    `Total lines: ${totalLines}, kept: ${savedLines}, duplicates dropped: ${droppedLines} (${totalLines > 0 ? (droppedLines / totalLines * 100).toFixed(2) : '0.00'}%).`,
    'applyEasyList'
  );

  return filePath;
}
