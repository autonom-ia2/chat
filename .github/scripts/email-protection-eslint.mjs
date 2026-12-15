import { ESLint } from 'eslint';
import { existsSync, readdirSync } from 'node:fs';
import { mkdir, writeFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

// This is already a warning in the repository. Dynamic key contracts are covered
// by the real-locale render suite; all other warnings and every lint error fail.
export function violations(results) {
  return results.flatMap(file =>
    file.messages.filter(
      message =>
        message.severity === 2 ||
        message.ruleId !== '@intlify/vue-i18n/no-dynamic-keys'
    )
  );
}

const DASHBOARD_CATALOG = './app/javascript/dashboard/i18n/locale/en/*.json';

// Standalone apps keep their own English catalog, never in the dashboard's: `<app>/i18n/en.json` (public_booking_v2)
// or `<app>/i18n/locale/en.json` (widget, survey).
const STANDALONE_CATALOGS = ['i18n/en.json', 'i18n/locale/en.json'];

// Shared files that only one standalone app renders, checked against that app's catalog (#3617: the widget's CSAT).
const SHARED_FILES_OF_APP = {
  widget: ['app/javascript/shared/components/CustomerSatisfaction.vue'],
};

export function catalogOf(app, root = 'app/javascript') {
  const found = STANDALONE_CATALOGS.find(file =>
    existsSync(`${root}/${app}/${file}`)
  );
  return found && `./${root}/${app}/${found}`;
}

export function standaloneApps(root = 'app/javascript') {
  return readdirSync(root, { withFileTypes: true })
    .filter(entry => entry.isDirectory())
    .map(entry => entry.name)
    .filter(app => catalogOf(app, root))
    .sort();
}

// English catalogs only, each file checked against its own app's: a dashboard key never resolves through a public
// app's catalog, nor the other way round.
export function localeConfig(apps) {
  return {
    settings: { 'vue-i18n': { localeDir: DASHBOARD_CATALOG } },
    overrides: apps.map(app => ({
      files: [`app/javascript/${app}/**`, ...(SHARED_FILES_OF_APP[app] || [])],
      settings: {
        'vue-i18n': { localeDir: catalogOf(app) },
      },
    })),
  };
}

async function main(files) {
  if (!files.length)
    throw new Error('Refusing an empty frontend lint selection');
  const eslint = new ESLint({
    overrideConfig: {
      ...localeConfig(standaloneApps()),
      rules: { '@intlify/vue-i18n/no-missing-keys': 'error' },
    },
  });
  const results = await eslint.lintFiles(files);
  const target = 'tmp/email436/ci/eslint.json';
  await mkdir(dirname(target), { recursive: true });
  await writeFile(target, JSON.stringify(results, null, 2));
  const failures = violations(results);
  const warnings = results.reduce((sum, file) => sum + file.warningCount, 0);
  console.log(
    `ESLint: ${results.length} files, ${failures.length} blocking findings, ${warnings} dynamic-key warnings`
  );
  if (failures.length) {
    console.error((await eslint.loadFormatter('stylish')).format(results));
    process.exitCode = 1;
  }
}

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  main(process.argv.slice(2)).catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
