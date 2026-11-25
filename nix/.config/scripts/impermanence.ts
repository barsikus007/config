#!/usr/bin/env bun
import { existsSync, lstatSync, readdirSync, readlinkSync, statSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { checkNixDir, hasSubmounts, readMountPoints } from './lib/fs';
import { c, type Command, die, dispatch, naturalCompare, parseCli } from './lib/shell';

type Status = 'orphaned' | 'nixStore' | 'persistent' | 'shit' | 'conflict' | 'submount' | 'volatile';

//? compare live directory against persistent and shit counterparts
async function diff(...args: string[]): Promise<number> {
  const { flags, positionals } = parseCli(args, {
    name: 'pdiff',
    positional: '[path]',
    summary: 'compare directory against /persistent/ and /shit/ counterparts',
    flags: {
      all: { aliases: ['--all', '-a'], desc: 'show all entries including nix store, persistent, and shit' },
      shallow: { aliases: ['--shallow', '--max-depth=1'], desc: 'do not recurse into submount directories' },
    },
  });
  const target = positionals[0] ?? '.';
  const { all: showAll, shallow } = flags;

  const persistDev = statSync('/persistent', { throwIfNoEntry: false })?.dev ?? die('/persistent directory not found');
  const mounts = await readMountPoints();
  const shitDev = mounts.has('/shit') ? (statSync('/shit', { throwIfNoEntry: false })?.dev ?? null) : null;

  const abs = resolve(target);
  const isPersistPath = abs === '/persistent' || abs.startsWith('/persistent/');
  const isShitPath = shitDev !== null && (abs === '/shit' || abs.startsWith('/shit/'));
  const liveDir = isPersistPath
    ? abs.slice('/persistent'.length) || '/'
    : isShitPath
      ? abs.slice('/shit'.length) || '/'
      : abs;
  const persistDir = liveDir === '/' ? '/persistent' : '/persistent' + liveDir;
  const shitDir = shitDev !== null ? (liveDir === '/' ? '/shit' : '/shit' + liveDir) : null;

  if (!existsSync(liveDir) && !existsSync(persistDir) && !(shitDir && existsSync(shitDir))) {
    die(`path does not exist: ${abs}`);
  }

  const checkItem = (
    lPath: string,
    pPath: string,
    sPath: string | null,
    inLive: boolean,
    inPersist: boolean,
    inShit: boolean,
  ): { status: Status; detail?: string; leftover?: string } => {
    if (!inLive) {
      if (inPersist && inShit) return { status: 'orphaned', detail: ' (in /persistent/ and /shit/)' };
      if (inShit) return { status: 'orphaned', detail: ' (in /shit/)' };
      return { status: 'orphaned', detail: shitDev !== null ? ' (in /persistent/)' : undefined };
    }
    const lst = lstatSync(lPath, { throwIfNoEntry: false });
    if (!lst) return { status: 'volatile' };

    if (lst.isSymbolicLink()) {
      try {
        const symTarget = readlinkSync(lPath);
        if (symTarget.includes('/nix/store/')) return { status: 'nixStore', detail: symTarget };
      } catch {}
      const targetDev = statSync(lPath, { throwIfNoEntry: false })?.dev;
      if (targetDev === persistDev) return { status: 'persistent' };
      if (shitDev !== null && targetDev === shitDev) return { status: 'shit' };
      return { status: 'volatile' };
    }

    const st = statSync(lPath, { throwIfNoEntry: false });
    if (!st) return { status: 'volatile' };

    if (st.dev === persistDev) {
      if (inPersist) {
        const pStat = statSync(pPath, { throwIfNoEntry: false });
        if (!pStat || st.ino !== pStat.ino) return { status: 'conflict' };
      }
      const leftover = inShit && !hasSubmounts(lPath, mounts) ? ' (leftover in /shit/)' : undefined;
      return { status: 'persistent', leftover };
    }

    if (shitDev !== null && st.dev === shitDev) {
      if (inShit && sPath) {
        const sStat = statSync(sPath, { throwIfNoEntry: false });
        if (!sStat || st.ino !== sStat.ino) return { status: 'conflict' };
      }
      const leftover = inPersist && !hasSubmounts(lPath, mounts) ? ' (leftover in /persistent/)' : undefined;
      return { status: 'shit', leftover };
    }

    if (lst.isDirectory() && hasSubmounts(lPath, mounts)) return { status: 'submount' };
    if (inPersist || inShit) return { status: 'conflict' };

    if (lst.isDirectory()) {
      const nix = checkNixDir(lPath);
      if (nix === 'all-nix') return { status: 'nixStore' };
      return { status: 'volatile', detail: nix === 'partial-nix' ? ' (partial nix)' : undefined };
    }
    return { status: 'volatile' };
  };

  const isSingleFile =
    (existsSync(liveDir) && !lstatSync(liveDir).isDirectory()) ||
    (!existsSync(liveDir) && existsSync(persistDir) && !lstatSync(persistDir).isDirectory()) ||
    (!existsSync(liveDir) && shitDir !== null && existsSync(shitDir) && !lstatSync(shitDir).isDirectory());

  console.log(`${c.bold('live:')}    ${liveDir}${isSingleFile ? '' : '/'}`);
  console.log(`${c.bold('persist:')} ${persistDir}${isSingleFile ? '' : '/'}`);
  if (shitDir) console.log(`${c.bold('shit:')}    ${shitDir}${isSingleFile ? '' : '/'}`);
  console.log('');

  if (isSingleFile) {
    const inLive = existsSync(liveDir);
    const inPersist = existsSync(persistDir);
    const inShit = shitDir !== null && existsSync(shitDir);
    const { status, detail, leftover } = checkItem(liveDir, persistDir, shitDir, inLive, inPersist, inShit);
    if (status === 'nixStore') console.log(`${c.cyan('❄️ managed by nix store')} (symlink -> ${detail})`);
    else if (status === 'persistent') console.log(`${c.green('🔒 persistent')} (mounted from /persistent/)`);
    else if (status === 'shit') console.log(`${c.yellow('💩 shit')} (mounted from /shit/)`);
    else if (status === 'conflict') {
      console.log(`${c.red('⚡ split conflict')} (exists in both, but not mounted; live will be lost on reboot)`);
    } else if (status === 'orphaned') {
      console.log(`${c.yellow('👻 orphaned in persistence')} (exists${detail ?? ' in /persistent/'} but unmounted)`);
    } else console.log(`${c.red('⚠️ volatile')} (lives on rootfs, will be deleted on reboot)`);
    if (leftover) console.log(c.yellow(`👻 orphaned${leftover}`));
    return 0;
  }

  if (!existsSync(liveDir)) {
    const where =
      existsSync(persistDir) && shitDir && existsSync(shitDir)
        ? 'in /persistent/ and /shit/'
        : shitDir && existsSync(shitDir)
          ? 'in /shit/'
          : 'in /persistent/';
    console.log(`${c.yellow(`👻 orphaned directory ${where}`)} (missing in live system)\n`);
    return 0;
  }
  const liveDev = statSync(liveDir).dev;
  if (liveDev === persistDev) {
    console.log(`${c.green('status:')} entire directory is persistent (mounted from /persistent/)\n`);
    if (shitDir && existsSync(shitDir) && !hasSubmounts(liveDir, mounts)) {
      console.log(c.yellow(`warning: leftover also exists at ${shitDir}\n`));
    }
    return 0;
  }
  if (shitDev !== null && liveDev === shitDev) {
    console.log(`${c.yellow('status:')} entire directory is in shit (mounted from /shit/)\n`);
    if (existsSync(persistDir) && !hasSubmounts(liveDir, mounts)) {
      console.log(c.yellow(`warning: leftover also exists at ${persistDir}\n`));
    }
    return 0;
  }

  const res = {
    conflict: [] as string[],
    orphaned: [] as string[],
    volatile: [] as string[],
    partial: [] as string[],
    nixStore: [] as string[],
    persistent: [] as string[],
    shit: [] as string[],
  };

  const scan = (currLive: string, currPersist: string, currShit: string | null): void => {
    const liveEntries = new Set<string>();
    const persistEntries = new Set<string>();
    const shitEntries = new Set<string>();
    const names = new Set<string>();

    try {
      if (existsSync(currLive)) {
        for (const e of readdirSync(currLive)) {
          liveEntries.add(e);
          names.add(e);
        }
      }
    } catch {}

    try {
      if (existsSync(currPersist)) {
        for (const e of readdirSync(currPersist)) {
          persistEntries.add(e);
          names.add(e);
        }
      }
    } catch {}

    try {
      if (currShit && existsSync(currShit)) {
        for (const e of readdirSync(currShit)) {
          shitEntries.add(e);
          names.add(e);
        }
      }
    } catch {}

    for (const name of names) {
      const lPath = join(currLive, name);
      const pPath = join(currPersist, name);
      const sPath = currShit ? join(currShit, name) : null;
      const inLive = liveEntries.has(name);
      const inPersist = persistEntries.has(name);
      const inShit = shitEntries.has(name);
      const isDir = inLive
        ? (lstatSync(lPath, { throwIfNoEntry: false })?.isDirectory() ?? false)
        : inPersist
          ? (statSync(pPath, { throwIfNoEntry: false })?.isDirectory() ?? false)
          : sPath !== null && (statSync(sPath, { throwIfNoEntry: false })?.isDirectory() ?? false);
      const rel = relative(liveDir, lPath) + (isDir ? '/' : '');

      const { status, detail, leftover } = checkItem(lPath, pPath, sPath, inLive, inPersist, inShit);
      if (leftover) res.orphaned.push(rel + leftover);
      if (status === 'submount') {
        if (shallow) {
          let count = 0;
          for (const m of mounts) if (m === lPath || m.startsWith(lPath + '/')) count++;
          res.partial.push(`${rel} (${count} submount${count > 1 ? 's' : ''})`);
        } else {
          scan(lPath, pPath, sPath);
        }
      } else if (status === 'orphaned') res.orphaned.push(rel + (detail ?? ''));
      else if (status === 'conflict') res.conflict.push(rel);
      else if (status === 'nixStore') res.nixStore.push(rel);
      else if (status === 'persistent') res.persistent.push(rel);
      else if (status === 'shit') res.shit.push(rel);
      else res.volatile.push(rel + (detail ?? ''));
    }
  };

  scan(liveDir, persistDir, shitDir);
  for (const list of Object.values(res)) list.sort(naturalCompare);

  const printSection = (header: string, items: string[], format = (s: string) => s): void => {
    if (items.length === 0) return;
    console.log(header);
    for (const item of items) console.log(`  ${format(item)}`);
    console.log('');
  };

  printSection(c.red('⚡ split conflicts') + c.dim(' (unmounted in both, live lost on reboot):'), res.conflict, c.red);
  printSection(
    c.yellow('👻 orphaned in persistence') + c.dim(' (exists in storage, not mounted):'),
    res.orphaned,
    c.yellow,
  );
  printSection(c.red('⚠️ volatile') + c.dim(' (unmounted on rootfs, lost on reboot):'), res.volatile);
  printSection(c.cyan('📦 partially mounted') + c.dim(' (rootfs dir with persistent submounts):'), res.partial);
  if (showAll) {
    printSection(c.cyan('❄️ nix store') + c.dim(' (home-manager declarative):'), res.nixStore, c.dim);
    printSection(c.green('🔒 persistent') + c.dim(' (mounted from /persistent/):'), res.persistent, c.green);
    printSection(c.yellow('💩 shit') + c.dim(' (mounted from /shit/):'), res.shit, c.yellow);
  }

  const parts = [
    res.conflict.length > 0 ? c.red(`${res.conflict.length} conflict`) : null,
    res.orphaned.length > 0 ? c.yellow(`${res.orphaned.length} orphaned`) : null,
    res.volatile.length > 0 ? c.red(`${res.volatile.length} volatile`) : null,
    res.partial.length > 0 ? c.cyan(`${res.partial.length} partial`) : null,
    c.dim(`${res.nixStore.length} nix`),
    c.green(`${res.persistent.length} persistent`),
    shitDev !== null || res.shit.length > 0 ? c.yellow(`${res.shit.length} shit`) : null,
  ].filter(Boolean);

  console.log(`${c.bold('summary:')} ${parts.join(', ')}`);
  if (!showAll && (res.nixStore.length > 0 || res.persistent.length > 0 || res.shit.length > 0)) {
    console.log(c.dim('run with --all to view nix store, persistent, and shit entries'));
  }
  console.log('');
  return 0;
}

export const commands: Record<string, Command> = {
  diff: { alias: 'pdiff', extraAliases: ['persist-diff'], run: diff },
};

const rawArgs = process.argv.slice(2);
if (rawArgs.length === 0 || !commands[rawArgs[0]]) {
  process.argv = [process.argv[0], process.argv[1], 'diff', ...rawArgs];
}

if (import.meta.main) await dispatch(commands, 'impermanence');
