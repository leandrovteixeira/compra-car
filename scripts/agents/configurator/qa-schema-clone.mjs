// Schema-only catalog reconstruction. Input is a SELECT export, never a data dump.
import { readFile, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
const q = (x) => '"' + String(x).replaceAll('"', '""') + '"';
const lit = (x) => "'" + String(x).replaceAll("'", "''") + "'";
export function buildQaSchema(snapshot) {
  const s = snapshot,
    out = ['set check_function_bodies=off; set statement_timeout=0;'];
  const tables = new Map(s.tables.map((t) => [t.oid, t]));
  const name = (t) => q(t.schema) + '.' + q(t.name);
  for (const r of s.roles)
    out.push(
      `do $role$ begin if not exists(select 1 from pg_roles where rolname=${lit(r.name)}) then create role ${q(r.name)} nologin; end if; end $role$;`,
    );
  for (const n of s.schemas.filter((n) => !['cron', 'net'].includes(n.name)))
    out.push(`create schema if not exists ${q(n.name)};`);
  for (const e of s.extensions.filter((e) => e.name !== 'plpgsql'))
    out.push(
      `create extension if not exists ${q(e.name)} with schema ${q(e.schema)} version ${lit(e.version)};`,
    );
  for (const n of s.schemas) out.push(`create schema if not exists ${q(n.name)};`);
  for (const t of s.types) {
    if (t.kind === 'e')
      out.push(`create type ${q(t.schema)}.${q(t.name)} as enum(${t.labels.map(lit).join(',')});`);
    else
      out.push(
        `create domain ${q(t.schema)}.${q(t.name)} as ${t.base}${t.default ? ' default ' + t.default : ''}${t.notnull ? ' not null' : ''};`,
      );
  }
  const compositeGroups = Map.groupBy(s.composites ?? [], (x) => x.nspname + '.' + x.typname);
  for (const entries of compositeGroups.values())
    out.push(
      `create type ${q(entries[0].nspname)}.${q(entries[0].typname)} as (${entries.map((x) => q(x.attname) + ' ' + x.type).join(',')});`,
    );
  // Realtime's generated claims_role column resolves this function at CREATE TABLE.
  for (const f of s.functions.filter((f) => f.schema === 'realtime' && f.name === 'to_regrole'))
    out.push(f.definition + ';');
  for (const seq of s.sequences.filter((x) => x.dependency !== 'i')) {
    const t = tables.get(seq.table);
    out.push(
      `create sequence ${name(t)} as ${seq.type} start ${seq.start} increment ${seq.increment} minvalue ${seq.min} maxvalue ${seq.max} cache ${seq.cache} ${seq.cycle ? 'cycle' : 'no cycle'};`,
    );
  }
  for (const t of s.tables.filter((t) => ['r', 'p'].includes(t.kind))) {
    const cols = s.columns.filter((c) => c.table === t.oid).sort((a, b) => a.number - b.number);
    out.push(
      `create table ${name(t)}(${cols
        .map((c) => {
          let col = q(c.name) + ' ' + c.type;
          if (c.identity)
            col += ' generated ' + (c.identity === 'a' ? 'always' : 'by default') + ' as identity';
          else if (c.generated) col += ' generated always as (' + c.default + ') stored';
          else if (c.default) col += ' default ' + c.default;
          if (c.notnull) col += ' not null';
          return col;
        })
        .join(
          ',',
        )})${t.partition ? ' partition by ' + t.partition : ''}${t.options?.length ? ' with (' + t.options.join(',') + ')' : ''};`,
    );
  }
  // Function bodies can refer forward to other functions and views.
  for (const f of s.functions) out.push(f.definition + ';');
  // Views are topologically restored by the runner, not silently stubbed.
  const views = s.tables
    .filter((t) => ['v', 'm'].includes(t.kind))
    .map((t) => ({
      name: name(t),
      sql: `create ${t.kind === 'm' ? 'materialized ' : ''}view ${name(t)}${t.options?.length ? ' with (' + t.options.join(',') + ')' : ''} as ${t.view.replace(/;\s*$/, '')}${t.kind === 'm' ? ' with no data' : ''};`,
    }));
  const post = [];
  for (const seq of s.sequences.filter((x) => x.dependency === 'a' && x.ownerTable)) {
    const col = s.columns.find((c) => c.table === seq.ownerTable && c.number === seq.ownerColumn);
    post.push(
      `alter sequence ${name(tables.get(seq.table))} owned by ${name(tables.get(seq.ownerTable))}.${q(col.name)};`,
    );
  }
  for (const c of [...s.constraints].sort((a, b) => (a.type === 'f') - (b.type === 'f')))
    post.push(
      `alter table ${name(tables.get(c.table))} add constraint ${q(c.name)} ${c.definition};`,
    );
  for (const i of s.indexes) post.push(i.definition + ';');
  for (const t of s.triggers) {
    post.push(t.definition + ';');
    if (t.enabled !== 'O')
      post.push(
        `alter table ${name(tables.get(t.table))} ${t.enabled === 'D' ? 'disable' : t.enabled === 'R' ? 'enable replica' : 'enable always'} trigger ${q(t.name)};`,
      );
  }
  for (const t of s.tables.filter((t) => t.kind !== 'S')) {
    if (t.rls) post.push(`alter table ${name(t)} enable row level security;`);
    if (t.forceRls) post.push(`alter table ${name(t)} force row level security;`);
  }
  for (const p of s.policies)
    post.push(
      `create policy ${q(p.name)} on ${name(tables.get(p.table))} as ${p.permissive ? 'permissive' : 'restrictive'} for ${{ r: 'select', a: 'insert', w: 'update', d: 'delete', '*': 'all' }[p.cmd]} to ${p.roles.map((x) => (x === 'PUBLIC' ? 'public' : q(x))).join(',')}${p.qual ? ' using (' + p.qual + ')' : ''}${p.check ? ' with check (' + p.check + ')' : ''};`,
    );
  function acl(kind, object, entries, owner) {
    post.push(`revoke all on ${kind} ${object} from public,anon,authenticated,service_role;`);
    if (entries === null) {
      if (kind === 'function') post.push(`grant execute on function ${object} to public;`);
      return;
    }
    const privs = {
      a: 'insert',
      r: 'select',
      w: 'update',
      d: 'delete',
      D: 'truncate',
      x: 'references',
      t: 'trigger',
      m: 'maintain',
      U: 'usage',
      C: 'create',
      X: 'execute',
    };
    for (const entry of entries ?? []) {
      const [who, tail] = entry.split('='),
        codes = tail.split('/')[0];
      const role = who ? q(who.replace(/^"|"$/g, '')) : 'public';
      if (who === owner) continue;
      for (let i = 0; i < codes.length; i++) {
        const code = codes[i];
        if (code === '*') continue;
        if (!privs[code]) throw new Error('Unsupported ACL privilege');
        post.push(
          `grant ${privs[code]} on ${kind} ${object} to ${role}${codes[i + 1] === '*' ? ' with grant option' : ''};`,
        );
      }
    }
  }
  for (const n of s.schemas) {
    post.push(`alter schema ${q(n.name)} owner to ${q(n.owner)};`);
    acl('schema', q(n.name), n.acl, n.owner);
  }
  for (const t of [...s.tables].sort((a, b) => (a.kind === 'S') - (b.kind === 'S'))) {
    const kind =
      t.kind === 'S'
        ? 'sequence'
        : t.kind === 'v'
          ? 'view'
          : t.kind === 'm'
            ? 'materialized view'
            : 'table';
    post.push(`alter ${kind} ${name(t)} owner to ${q(t.owner)};`);
    acl(t.kind === 'S' ? 'sequence' : 'table', name(t), t.acl, t.owner);
  }
  for (const f of s.functions) {
    const signature = q(f.schema) + '.' + q(f.name) + '(' + f.args + ')';
    post.push(`alter function ${signature} owner to ${q(f.owner)};`);
    acl('function', signature, f.acl, f.owner);
  }
  const privilege = {
    a: 'insert',
    r: 'select',
    w: 'update',
    d: 'delete',
    D: 'truncate',
    x: 'references',
    t: 'trigger',
    m: 'maintain',
    U: 'usage',
    C: 'create',
    X: 'execute',
  };
  for (const c of s.columns.filter((c) => c.acl)) {
    const t = tables.get(c.table);
    for (const entry of c.acl) {
      const [role, tail] = entry.split('=');
      const codes = tail.split('/')[0];
      for (let i = 0; i < codes.length; i++)
        if (codes[i] !== '*')
          post.push(
            `grant ${privilege[codes[i]]}(${q(c.name)}) on table ${name(t)} to ${role ? q(role) : 'public'}${codes[i + 1] === '*' ? ' with grant option' : ''};`,
          );
    }
  }
  for (const d of s.defaultAcls) {
    const kind = { r: 'tables', S: 'sequences', f: 'functions', T: 'types', n: 'schemas' }[d.kind];
    if (!kind) throw new Error('Unsupported default privilege kind');
    const prefix = `alter default privileges for role ${q(d.role)}${d.schema ? ' in schema ' + q(d.schema) : ''}`;
    post.push(`${prefix} revoke all on ${kind} from public,anon,authenticated,service_role;`);
    for (const entry of d.acl) {
      const [role, tail] = entry.split('='),
        codes = tail.split('/')[0];
      for (let i = 0; i < codes.length; i++)
        if (codes[i] !== '*')
          post.push(
            `${prefix} grant ${privilege[codes[i]]} on ${kind} to ${role ? q(role) : 'public'}${codes[i + 1] === '*' ? ' with grant option' : ''};`,
          );
    }
  }
  for (const m of s.memberships)
    post.push(
      `grant ${q(m.role)} to ${q(m.member)} with admin ${Boolean(m.admin)}, inherit ${Boolean(m.inherit)}, set ${Boolean(m.set)};`,
    );
  for (const r of [...s.roles].sort((a, b) => (a.name === 'postgres') - (b.name === 'postgres')))
    post.push(
      `alter role ${q(r.name)} ${r.super ? 'superuser' : 'nosuperuser'} ${r.bypassrls ? 'bypassrls' : 'nobypassrls'} ${r.inherit ? 'inherit' : 'noinherit'}${r.name === 'supabase_admin' ? ' login' : ''};`,
    );
  for (const r of s.roleSettings ?? []) {
    const separator = r.setting.indexOf('=');
    const key = r.setting.slice(0, separator),
      value = r.setting.slice(separator + 1);
    if (key === 'search_path' && !/^[A-Za-z0-9_.$",\\\s]+$/.test(value))
      throw new Error('Invalid schema search path');
    post.push(
      `alter role ${q(r.name)} set ${key} to ${key === 'search_path' ? value : lit(value)};`,
    );
  }
  for (const t of s.eventTriggers ?? []) {
    const functionName = t.function.split('(')[0].split('.').pop();
    const fn = s.functions.find((f) => f.name === functionName && f.args === '');
    if (!fn) throw new Error('Missing event trigger function ' + t.name);
    post.push(
      `create event trigger ${q(t.name)} on ${t.event}${t.tags?.length ? ' when tag in (' + t.tags.map(lit).join(',') + ')' : ''} execute function ${q(fn.schema)}.${q(fn.name)}();`,
    );
    post.push(`alter event trigger ${q(t.name)} owner to ${q(t.owner)};`);
    if (t.enabled !== 'O')
      post.push(
        `alter event trigger ${q(t.name)} ${t.enabled === 'D' ? 'disable' : t.enabled === 'R' ? 'enable replica' : 'enable always'};`,
      );
  }
  if (s.database) {
    post.push(`alter database ${q(s.database.name)} owner to ${q(s.database.owner)};`);
    post.push(
      `revoke all on database ${q(s.database.name)} from public,anon,authenticated,service_role;`,
    );
    const entries = Array.isArray(s.database.acl)
      ? s.database.acl
      : s.database.acl.slice(1, -1).split(',');
    const permissions = { C: 'create', T: 'temporary', c: 'connect' };
    for (const entry of entries) {
      const [role, tail] = entry.split('=');
      if (role === s.database.owner) continue;
      for (const code of tail.split('/')[0])
        if (code !== '*')
          post.push(
            `grant ${permissions[code]} on database ${q(s.database.name)} to ${role ? q(role) : 'public'};`,
          );
    }
  }
  return {
    pre: out.join('\n'),
    views,
    post: post.join('\n'),
    manifest: {
      sha256: createHash('sha256').update(JSON.stringify(s)).digest('hex'),
      tables: s.tables.length,
      columns: s.columns.length,
      functions: s.functions.length,
      constraints: s.constraints.length,
      triggers: s.triggers.length,
      policies: s.policies.length,
    },
  };
}
export function compareQaSchema(expected, actual) {
  function normalized(s) {
    const names = new Map(s.tables.map((t) => [t.oid, t.schema + '.' + t.name]));
    const acl = (entries, owner, kind = 'table') =>
      entries === null
        ? kind === 'function'
          ? ['=X']
          : []
        : (entries ?? [])
            .map((e) => e.split('/')[0])
            .filter((e) => !e.startsWith(owner + '='))
            .sort();
    const sorted = (values) => values.map((v) => JSON.stringify(v)).sort();
    return {
      schemas: sorted(s.schemas.map((n) => [n.name, n.owner, acl(n.acl, n.owner)])),
      extensions: sorted(s.extensions.map((e) => [e.name, e.schema, e.version])),
      types: sorted(
        s.types.map((t) => [t.schema, t.name, t.kind, t.labels, t.base, t.notnull, t.default]),
      ),
      memberships: sorted(s.memberships.map((m) => [m.role, m.member, m.admin, m.inherit, m.set])),
      roleSettings: sorted((s.roleSettings ?? []).map((r) => [r.name, r.setting])),
      eventTriggers: sorted(
        (s.eventTriggers ?? []).map((t) => [
          t.name,
          t.event,
          t.enabled,
          t.tags,
          t.function.split('(')[0].split('.').pop(),
          t.owner,
        ]),
      ),
      sequences: sorted(
        s.sequences.map((v) => [
          names.get(v.table),
          v.type,
          v.start,
          v.increment,
          v.min,
          v.max,
          v.cache,
          v.cycle,
          names.get(v.ownerTable),
          s.columns.find((c) => c.table === v.ownerTable && c.number === v.ownerColumn)?.name,
          v.dependency,
        ]),
      ),
      database: s.database
        ? sorted([
            [
              s.database.name,
              s.database.owner,
              acl(
                Array.isArray(s.database.acl)
                  ? s.database.acl
                  : s.database.acl.slice(1, -1).split(','),
                s.database.owner,
              ),
            ],
          ])
        : [],
      tables: sorted(
        s.tables.map((t) => [
          t.schema,
          t.name,
          t.kind,
          t.owner,
          t.rls,
          t.forceRls,
          t.options,
          t.partition,
          t.view,
          acl(t.acl, t.owner),
        ]),
      ),
      columns: sorted(
        s.columns.map((c) => [
          names.get(c.table),
          c.name,
          c.type,
          c.notnull,
          c.identity,
          c.generated,
          c.default,
          acl(c.acl, names.get(c.table)?.split('.')[0]),
        ]),
      ),
      constraints: sorted(
        s.constraints.map((c) => [names.get(c.table), c.name, c.type, c.definition, c.validated]),
      ),
      indexes: sorted(s.indexes.map((i) => [names.get(i.table), i.name, i.definition])),
      functions: sorted(
        s.functions.map((f) => [
          f.schema,
          f.name,
          f.args,
          f.owner,
          f.definition,
          acl(f.acl, f.owner, 'function'),
        ]),
      ),
      triggers: sorted(
        s.triggers.map((t) => [names.get(t.table), t.name, t.enabled, t.definition]),
      ),
      policies: sorted(
        s.policies.map((p) => [
          names.get(p.table),
          p.name,
          p.permissive,
          [...p.roles].sort(),
          p.cmd,
          p.qual,
          p.check,
        ]),
      ),
      roles: sorted(s.roles.map((r) => [r.name, r.super, r.bypassrls, r.inherit])),
      defaultAcls: sorted(s.defaultAcls.map((d) => [d.role, d.schema, d.kind, acl(d.acl, d.role)])),
    };
  }
  const e = normalized(expected),
    a = normalized(actual),
    differences = {};
  for (const key of Object.keys(e)) {
    const missing = e[key].filter((v) => !a[key].includes(v));
    const extra = a[key].filter((v) => !e[key].includes(v));
    if (missing.length || extra.length)
      differences[key] = {
        missing: missing.slice(0, 4),
        extra: extra.slice(0, 4),
        missingCount: missing.length,
        extraCount: extra.length,
      };
  }
  return differences;
}
if (process.argv[1]?.replaceAll('\\', '/').endsWith('/qa-schema-clone.mjs')) {
  const [input, output] = process.argv.slice(2);
  if (!input || !output) throw new Error('Schema export input and new output are required');
  await writeFile(
    output,
    JSON.stringify(buildQaSchema(JSON.parse(await readFile(input, 'utf8')))),
    { flag: 'wx' },
  );
}
