#!/usr/bin/env node
// Optional measurement host; never a compiler authority or native gate dependency.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

export function normalize(observation) {
  const {kind, reason, contract, cause} = observation;
  const detail = reason.replace(/^complete context required: /, '');
  // This is a first-failure umbrella, not an additional independent cause.
  // The exhaustive observer records the actual closure/iterator/macro/etc.
  // boundary separately; retain the umbrella witness only as provenance.
  if (detail === 'macro, trait, iterator, closure or generated-helper inputs') return null;
  if (kind === 'macro') return `macro ${contract}`;
  if (reason.startsWith('complete context required: ') || kind === 'inspection') {
    if (/where-clause|outlives/.test(detail)) return 'where clause';
    if (/applied or relaxed trait bound/.test(detail)) return 'applied bound';
    if (/nominal, generic or callable type inputs/.test(detail)) return 'nominal/generic/callable type';
    if (/^unresolved input /.test(detail)) return detail;
    return detail;
  }
  const message = cause?.message ?? reason;
  let feature;
  if (/\bRefCell\b/.test(message)) feature = 'RefCell';
  else if (/std::cell::Ref(?:Mut)?\b/.test(message)) feature = 'Ref/RefMut';
  else if (/\bno_std\b/.test(message)) feature = 'no_std';
  else if (/unsupported construct: (unsafe|dyn|extern|static)\b/.test(message)) feature = message.match(/unsupported construct: (unsafe|dyn|extern|static)\b/)[1];
  else if (/macro/.test(message)) feature = `macro ${message.match(/(?:macro(?: invocation)?[ :`]+)([\w:]+)!?/)?.[1] ?? message}`;
  else feature = `${cause?.code ?? 'boundary'}: ${message}`;
  if (kind === 'coherence') return `coherence-on-refused-producer of trait ${contract || 'unknown'} / ${feature}`;
  return feature;
}

// Exact observed sets and independently closed sets are separate populations.
// A pair's combined count includes either singleton; its exact-pair count does not.
export function rank(rows) {
  const blocked = rows.filter(row => row.status === 'blocked');
  const causes = [...new Set(blocked.flatMap(row => row.blockers))].sort();
  const singles = new Map(causes.map(cause => [cause, []]));
  const pairs = new Map();
  for (const row of blocked) {
    if (row.blockers.length === 1) singles.get(row.blockers[0]).push(row.key);
    if (row.blockers.length === 2) {
      const key = JSON.stringify(row.blockers);
      if (!pairs.has(key)) pairs.set(key, []);
      pairs.get(key).push(row.key);
    }
  }
  const byKey = new Map(rows.map(row => [row.key, row]));
  const entry = (causes, exact, combined) => ({
    causes, exact_observed: exact.length, combined_observed: combined.length,
    exact_closed: exact.filter(key => byKey.get(key).inspection_complete).length,
    exact_open: exact.filter(key => !byKey.get(key).inspection_complete).length,
    combined_closed: combined.filter(key => byKey.get(key).inspection_complete).length,
    combined_open: combined.filter(key => !byKey.get(key).inspection_complete).length,
    singleton_components: causes.map(cause=>({cause,closed:singles.get(cause).filter(key=>byKey.get(key).inspection_complete).length,open:singles.get(cause).filter(key=>!byKey.get(key).inspection_complete).length})),
    actual_admissions: 0, exact_rows: exact, rows: combined,
  });
  const singleEntries = causes.map(cause => entry([cause], singles.get(cause), singles.get(cause)));
  // Include every pair with observed exact-pair rows, plus pairs of nonempty
  // singletons. Pairs with no exact rows and an empty singleton add no payoff.
  const nonempty = causes.filter(cause => singles.get(cause).length);
  for (let i = 0; i < nonempty.length; i++) for (let j = i + 1; j < nonempty.length; j++) {
    const key = JSON.stringify([nonempty[i], nonempty[j]]);
    if (!pairs.has(key)) pairs.set(key, []);
  }
  const pairEntries = [...pairs].map(([key, exact]) => {
    const causes = JSON.parse(key);
    return entry(causes, exact, [...singles.get(causes[0]), ...singles.get(causes[1]), ...exact]);
  });
  const compare = (a, b) => b.combined_closed - a.combined_closed
    || b.combined_observed - a.combined_observed || b.exact_observed - a.exact_observed
    || JSON.stringify(a.causes).localeCompare(JSON.stringify(b.causes), 'en');
  singleEntries.sort(compare); pairEntries.sort(compare);
  const entries = [...singleEntries, ...pairEntries].sort(compare);
  return {singles: singleEntries, pairs: pairEntries, entries};
}
// Incidence counts a cause once per blocked root/mode/row, including larger sets.
// It measures observation coverage, never rows admitted after a hypothetical fix.
export function incidence(rows) {
  const causes = new Map();
  for (const row of rows.filter(row => row.status === 'blocked')) {
    for (const cause of new Set(row.blockers)) {
      if (!causes.has(cause)) causes.set(cause,{cause,observed:0,closed:0,open:0,rows:[]});
      const entry=causes.get(cause); entry.observed++;
      if(row.inspection_complete)entry.closed++;else entry.open++;
      entry.rows.push(row.key);
    }
  }
  return [...causes.values()].sort((a,b)=>b.observed-a.observed||a.cause.localeCompare(b.cause,'en'));
}
export function inputLocations(commands,inputRoot) {
  const roots=[...new Set(commands.map(command=>command.cwd))];
  if(inputRoot)assert.equal(new Set(roots.map(root=>path.basename(root))).size,roots.length,
    'relocated roots need distinct directory names');
  return Object.fromEntries(roots.map(root=>[root,inputRoot?path.join(path.resolve(inputRoot),path.basename(root)):root]));
}
const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
function tree(root) {
  const rows = [];
  function visit(dir) {
    for (const entry of fs.readdirSync(dir, {withFileTypes: true}).sort((a,b) => a.name.localeCompare(b.name))) {
      const file = path.join(dir, entry.name);
      if (entry.isDirectory()) visit(file);
      else if (entry.isFile()) rows.push([path.relative(root, file), sha(fs.readFileSync(file))]);
      else if (entry.isSymbolicLink()) rows.push([path.relative(root, file), 'symlink:' + fs.readlinkSync(file)]);
      else throw Error('unexpected input: ' + file);
    }
  }
  visit(root); return rows;
}
const escape = value => String(value).replaceAll('|', '\\|').replaceAll('\n', ' ');
export function report(data) {
  const incidences=data.incidence ?? incidence(data.rows);
  const population=['0','1','2','3+'].map(size=>{const selected=data.rows.filter(row=>row.status==='blocked'&&(size==='3+'?row.blockers.length>=3:row.blockers.length===Number(size)));return {size,closed:selected.filter(row=>row.inspection_complete).length,open:selected.filter(row=>!row.inspection_complete).length};});
  assert.equal(population.reduce((n,p)=>n+p.closed+p.open,0),data.summary.blocked);
  const frontierKinds=new Map();for(const row of data.rows){const kinds=new Set(row.unknown.map(index=>{const reason=data.witnesses[index].reason;return reason.includes('alternative')?'alternative certificates':reason.includes('coherence')?'coherence selection or producer':reason.includes('inspector boundary')?'unsupported inspection':reason.includes('binding or producer')?'refused binding or producer':reason.includes('macro')?'macro inputs':reason.includes('receiver')?'receiver/implementation selection':'other retained frontier';}));for(const kind of kinds)frontierKinds.set(kind,(frontierKinds.get(kind)??0)+1);}
  const lines = [
    '# Independent blocker-set census', '',
    `Baseline: \`${data.baseline}\`. Compiler source: \`${data.revision}\`.`, '',
    '## Result and interpretation', '',
    `The ten pinned reports contain **${data.summary.rows} row observations**: ${data.summary.checked} checked, ${data.summary.blocked} blocked and ${data.summary.rejected} rejected. Debug off/on observations are counted separately.`, '',
    `**Actual newly admitted rows: 0.** This mode changes no verdict. ${data.summary.open} rows have an explicit unknown frontier; ${data.summary.closed_blocked} blocked rows have a closed inspection inventory.`, '',
    'An exact observed singleton or pair is measured candidate work, **not a promised admission**. A future compiler must still replay/check the unchanged source. Rows with opaque producers, unresolved binding, alternative certificates or unsupported semantic inspection remain open. The closed columns exclude all of them; no open row is called admitted.', '',
    'The first cause/reason is copied verbatim from ordinary analysis. Synthetic complete-context reasons normalize by their semantic detail, never by the unrelated root diagnostic attached to them. Broad expression-summary failures are retained as provenance and excluded from normalized sets when the observer supplies their concrete expression boundaries. Coherence entries retain both the selected trait and the refused producer feature. Authenticated dependency paths enumerate their applicable producers and transitive function dependencies; uncertain receiver and alternative-certificate paths remain explicit unknowns. A poisoned lookup stops that dependency path; no guessed declaration is followed.', '',
    '## Paired control', '',
    '| Report | Rows | Checked | Blocked | Rejected | Raw on/off | Historical baseline | First causes |',
    '| --- | ---: | ---: | ---: | ---: | --- | --- | --- |',
    ...data.controls.map(c => `| ${c.report} | ${c.rows} | ${c.checked} | ${c.blocked} | ${c.rejected} | exact | ${c.baseline_equal?'exact':'changed (--current)'} | exact |`), '',
    'Raw on/off control compares the complete original item-catalog bytes (including every item, dependency and tombstone) and all ordinary diagnostic bytes. Only elapsed-time/resource `VELVALIA_STATS` records and the new measurement envelope are separated. Exit status, signal and stdout also match. The default also requires historical baseline byte identity; --current explicitly permits historical output changes after a later language slice. Source/provider/generated/library trees are hashed before and after and must equal the pinned baseline.', '',
    '## Complete refused-row partition', '',
    '| Observed set size | Closed inspection | Unknown frontier |', '| --- | ---: | ---: |',
    ...population.map(p=>`| ${p.size} | ${p.closed} | ${p.open} |`), '',
    'These disjoint rows sum to the complete blocked population. Unknown-frontier row incidences below may overlap and must not be summed:', '',
    '| Frontier family | Rows |', '| --- | ---: |',
    ...[...frontierKinds].sort((a,b)=>b[1]-a[1]||a[0].localeCompare(b[0])).map(([kind,count])=>`| ${kind} | ${count} |`), '',
    '## Ranked single causes and pairs', '',
    'Rows are ranked by closed combined count, then observed combined count, exact count and stable cause spelling. Pair combined count includes each singleton plus the exact pair; exact-pair count measures the additional rows requiring both. Open counts are investigation candidates only, and provide an upper bound only within that exact observed-set cohort. For each stratum, combined pair = singleton A + singleton B + exact pair. Pair union counts overlap and must not be summed vertically. The machine table includes each singleton component.', '',
    '| Rank | Cause set | Exact closed | Exact open | Combined closed | Combined open | Actual admissions |',
    '| ---: | --- | ---: | ---: | ---: | ---: | ---: |',
    ...data.ranking.entries.filter(e => e.exact_observed || e.combined_observed).map((e, i) => `| ${i+1} | ${e.causes.map(escape).join(' + ')} | ${e.exact_closed} | ${e.exact_open} | ${e.combined_closed} | ${e.combined_open} | 0 |`), '',
    '### Every cause, including zero singleton payoff', '',
    '| Cause | Closed singleton | Open singleton |', '| --- | ---: | ---: |',
    ...data.ranking.singles.map(e => `| ${escape(e.causes[0])} | ${e.exact_closed} | ${e.exact_open} |`), '',
    '## Rows behind the top five ranked entries', '',
  ];
  const rows = new Map(data.rows.map(row => [row.key,row]));
  for (const [i,e] of data.ranking.entries.filter(e=>e.combined_observed).slice(0,5).entries()) {
    lines.push(`### ${i+1}. ${e.causes.map(escape).join(' + ')}`, '',
      '| Root/mode | Anchor | Name | Observed set | Unknown frontiers |', '| --- | --- | --- | --- | ---: |');
    for(const key of e.rows) {
      const row = rows.get(key);
      lines.push(`| ${row.root}/${row.mode} | ${escape(row.id)} | ${escape(row.name)} | ${row.blockers.map(escape).join(' + ')} | ${row.unknown.length} |`);
    }
    lines.push('');
  }
  lines.push('## Blocker incidence and planning limits', '',
    'The largest exact observed pairs are open cohorts, not selected language slices. The table below ranks causes across every blocked set, including larger sets. Each cause is counted once per root/mode/row; rows and causes overlap, so these incidences must not be summed or interpreted as admissions. Inspector boundaries describe what this observer cannot yet prove, while source-refusal categories retain the actual language diagnostic.', '',
    '| Cause | Row incidence | Closed inspection | Unknown frontier |', '| --- | ---: | ---: | ---: |',
    ...incidences.slice(0,20).map(e=>'| '+escape(e.cause)+' | '+e.observed+' | '+e.closed+' | '+e.open+' |'), '',
    'No slice is selected from an open cohort by this report. Close the relevant inspection or source frontier, then rerun the same pinned inputs and use ordinary compiler outcomes to measure actual admissions. The complete incidence table and supporting row keys are in incidence.json and blocker-sets.json.', '');
  lines.push('## Reproduction', '', '```sh', data.command, '```', '',
    'Use a fresh output directory. `blocker-sets.json` contains every normalized set, first cause/reason, full row identity, transitive dependency list and indexed exact observation/frontier witnesses. `ranking.json` contains all singleton and relevant pair entries and their row keys. Raw paired captures remain under `off/` and `on/`. `inputs-before.json`, `inputs-after.json` and `controls.json` record the control outcome.', '',
    'This optional host command uses Node for capture/aggregation. The compiler measurement itself is checked velvalia; it does not authorize IR, execution, publication or edits. It is intentionally outside `tools/check.sh`.', '');
  return lines.join('\n');
}
export function rerank(directory) {
  const output=path.resolve(directory);
  const data=JSON.parse(fs.readFileSync(path.join(output,'blocker-sets.json'),'utf8'));
  assert.equal(data.schema,1);assert.equal(data.authorizing,false);
  for(const row of data.rows){
    assert.equal(row.inspection_complete,row.unknown.length===0);
    row.blockers=[...new Set(row.observations.map(index=>{assert(Number.isSafeInteger(index)&&index>=0&&index<data.witnesses.length);return normalize(data.witnesses[index]);}).filter(Boolean))].sort();
    if(row.status==='blocked')assert(row.blockers.length>0,'refused row has no normalized observation');
  }
  data.ranking=rank(data.rows);
  data.incidence=incidence(data.rows);
  data.aggregation_sha256=sha(fs.readFileSync(fileURLToPath(import.meta.url)));
  fs.writeFileSync(path.join(output,'blocker-sets.json'),JSON.stringify(data,null,2)+'\n');
  fs.writeFileSync(path.join(output,'ranking.json'),JSON.stringify(data.ranking,null,2)+'\n');
  fs.writeFileSync(path.join(output,'incidence.json'),JSON.stringify(data.incidence,null,2)+'\n');
  fs.writeFileSync(path.join(output,'report.md'),report(data));
  console.log(JSON.stringify({reranked:output,rows:data.rows.length,aggregation_sha256:data.aggregation_sha256}));
}
function main() {
  if(process.argv[2]==='--rerank'){assert.equal(process.argv.length,4);rerank(process.argv[3]);return;}
  const [compilerArg,baselineArg,outputArg,...options]=process.argv.slice(2);
  let strictBaseline=true,inputRoot=null;
  if(!compilerArg||!baselineArg||!outputArg)throw Error('usage: node tools/blocker-sets.mjs COMPILER BASELINE_DIRECTORY FRESH_OUTPUT_DIRECTORY [--current] [--input-root DIRECTORY]');
  for(let i=0;i<options.length;i++){
    if(options[i]==='--current'&&strictBaseline)strictBaseline=false;
    else if(options[i]==='--input-root'&&!inputRoot&&options[i+1]&&!options[i+1].startsWith('--'))inputRoot=path.resolve(options[++i]);
    else throw Error('unknown, repeated or incomplete option: '+options[i]);
  }
  const compiler = path.resolve(compilerArg), baseline = path.resolve(baselineArg), output = path.resolve(outputArg);
  assert(!fs.existsSync(output), 'output directory must be new');
  const reference = JSON.parse(fs.readFileSync(path.join(baseline, 'inputs-after.json')));
  const commandBytes = fs.readFileSync(path.join(baseline, 'commands.json'));
  const commands = JSON.parse(commandBytes), library = reference.library_path;
  assert.equal(commands.length,10); assert.equal(new Set(commands.map(r=>r.root+'-'+r.mode)).size,10);
  fs.mkdirSync(output, {recursive:true}); fs.mkdirSync(path.join(output,'off')); fs.mkdirSync(path.join(output,'on'));
  const save = (name, value) => fs.writeFileSync(path.join(output,name), JSON.stringify(value,null,2)+'\n');
  const rootPaths=inputLocations(commands,inputRoot);
  const roots=Object.keys(rootPaths);
  const inputs = () => ({compiler_path:compiler, compiler:sha(fs.readFileSync(compiler)), library_path:library,
    library:tree(library), source:tree(path.resolve('src')), commands_sha256:sha(commandBytes), root_paths:rootPaths, roots:Object.fromEntries(roots.map(root=>[root,tree(rootPaths[root])]))});
  const before = inputs();
  assert.deepEqual(before.roots,reference.roots,'pinned source/provider/generated inputs');
  assert.deepEqual(before.library,reference.library,'pinned library bytes');
  assert.equal(before.commands_sha256,reference.commands_sha256,'pinned command selection');
  save('inputs-before.json',before); fs.writeFileSync(path.join(output,'commands.json'),commandBytes);
  fs.copyFileSync(compiler,path.join(output,'compiler')); fs.chmodSync(path.join(output,'compiler'),0o755);
  const rows=[], witnesses=[], witnessIds=new Map(), controls=[];
  const witness = value => {const key=JSON.stringify(value); if(!witnessIds.has(key)){witnessIds.set(key,witnesses.length);witnesses.push(value);}return witnessIds.get(key);};
  const capture = (command, enabled) => {
    const stem=command.root+'-'+command.mode, dir=path.join(output,enabled?'on':'off');
    const args=command.args.map(a=>a==='$LIBRARY'?library:a); if(enabled)args.push('--blocker-sets');
    const stdout=fs.openSync(path.join(dir,stem+'.out'),'wx'), stderr=fs.openSync(path.join(dir,stem+'.err'),'wx');
    const env={...process.env}; delete env.OUT_DIR;
    const begin=process.hrtime.bigint(); let run;
    try {run=spawnSync(compiler,args,{cwd:rootPaths[command.cwd],env,stdio:['ignore',stdout,stderr]});}
    finally {fs.closeSync(stdout);fs.closeSync(stderr);}
    if(run.error)throw run.error;
    assert.equal(run.status,1,stem+' source refusal'); assert.equal(run.signal,null); assert.equal(fs.statSync(path.join(dir,stem+'.out')).size,0);
    const lines=fs.readFileSync(path.join(dir,stem+'.err'),'utf8').split('\n');
    const catalogs=lines.filter(line=>line.startsWith('VELVALIA_ITEMS '));
    const measurements=lines.filter(line=>line.startsWith('VELVALIA_BLOCKER_SETS '));
    assert.equal(catalogs.length,1); assert.equal(measurements.length,enabled?1:0);
    const raw=catalogs[0].slice('VELVALIA_ITEMS '.length)+'\n';
    const ordinary=lines.filter(line=>!line.startsWith('VELVALIA_ITEMS ')&&!line.startsWith('VELVALIA_BLOCKER_SETS ')&&!line.startsWith('VELVALIA_STATS ')).join('\n');
    fs.writeFileSync(path.join(dir,stem+'.items'),raw); fs.writeFileSync(path.join(dir,stem+'.ordinary'),ordinary);
    const baselineCatalogEqual=raw===fs.readFileSync(path.join(baseline,stem+'.items'),'utf8');
    const baselineOrdinaryEqual=ordinary===fs.readFileSync(path.join(baseline,stem+'.ordinary'),'utf8');
    if(strictBaseline){assert(baselineCatalogEqual,stem+' complete raw catalog');assert(baselineOrdinaryEqual,stem+' ordinary diagnostic bytes');}
    if(enabled){assert.equal(raw,fs.readFileSync(path.join(output,'off',stem+'.items'),'utf8'),stem+' mode-on/off complete raw catalog');assert.equal(ordinary,fs.readFileSync(path.join(output,'off',stem+'.ordinary'),'utf8'),stem+' mode-on/off ordinary bytes');}
    const catalog=JSON.parse(raw), measurement=enabled?JSON.parse(measurements[0].slice('VELVALIA_BLOCKER_SETS '.length)):null;
    const seconds=Number(process.hrtime.bigint()-begin)/1e9;
    console.log(JSON.stringify({report:stem,measurement:enabled,seconds,rows:catalog.items.length}));
    return {catalog,measurement,seconds,baselineCatalogEqual,baselineOrdinaryEqual};
  };
  for(const command of commands) {
    const off=capture(command,false), on=capture(command,true), stem=command.root+'-'+command.mode;
    assert.equal(on.measurement.schema,1); assert.equal(on.measurement.authorizing,false);
    assert.equal(on.measurement.items.length,off.catalog.items.length);
    for(let i=0;i<off.catalog.items.length;i++) {
      const original=off.catalog.items[i], observed=on.measurement.items[i];
      assert.equal(observed.id,original.id); assert.equal(observed.status,original.status);
      assert.deepEqual(observed.first_cause,original.cause); assert.equal(observed.first_reason,original.reason);
      assert.equal(observed.inspection_complete,observed.unknown.length===0);
      if(original.status==='checked'){assert.equal(observed.blockers.length,0);assert.equal(observed.unknown.length,0);}
      else assert(observed.blockers.length>0,'every refused row needs a blocker');
      const blockers=[...new Set(observed.blockers.map(normalize).filter(Boolean))].sort();
      rows.push({key:stem+'::'+original.id,root:command.root,mode:command.mode,...original,
        first_cause:observed.first_cause, first_reason:observed.first_reason, blockers,
        inspection_complete:observed.inspection_complete,
        observations:observed.blockers.map(witness),unknown:observed.unknown.map(witness),
        measured_dependencies:observed.dependencies});
    }
    const counts={checked:0,blocked:0,rejected:0};for(const row of off.catalog.items)counts[row.status]++;
    for(const [key,count]of Object.entries(counts))assert.equal(off.catalog[key],count);
    controls.push({report:stem,rows:off.catalog.items.length,...counts,off_seconds:off.seconds,on_seconds:on.seconds,
      complete_raw_catalog_equal:true,ordinary_equal:true,first_causes_equal:true,verdicts_equal:true,
      baseline_equal:off.baselineCatalogEqual&&off.baselineOrdinaryEqual});
    save('controls.json',controls);
  }
  const after=inputs();save('inputs-after.json',after);assert.deepEqual(after,before,'inputs stable throughout measurement');
  const ranking=rank(rows), summary={rows:rows.length,checked:rows.filter(r=>r.status==='checked').length,
    blocked:rows.filter(r=>r.status==='blocked').length,rejected:rows.filter(r=>r.status==='rejected').length,
    open:rows.filter(r=>!r.inspection_complete).length,
    closed_blocked:rows.filter(r=>r.status==='blocked'&&r.inspection_complete).length,actual_admissions:0,
    off_seconds:controls.reduce((n,c)=>n+c.off_seconds,0),on_seconds:controls.reduce((n,c)=>n+c.on_seconds,0)};
  const parent=spawnSync('git',['rev-parse','HEAD'],{encoding:'utf8'}).stdout.trim();
  const sourceManifest=before.source;
  const sourceSha256=sha(JSON.stringify(sourceManifest));
  const revision=parent+' + source SHA-256 '+sourceSha256;
  save('source-manifest.json',sourceManifest);
  const command='node tools/blocker-sets.mjs '+JSON.stringify(compiler)+' '+JSON.stringify(baseline)+' NEW_OUTPUT_DIRECTORY'+(strictBaseline?'':' --current')+(inputRoot?' --input-root '+JSON.stringify(inputRoot):'');
  const data={schema:1,authorizing:false,aggregation_sha256:sha(fs.readFileSync(fileURLToPath(import.meta.url))),strict_baseline:strictBaseline,baseline,revision,compiler_sha256:before.compiler,source_sha256:sourceSha256,command,summary,controls,ranking,incidence:incidence(rows),rows,witnesses};
  save('blocker-sets.json',data);save('ranking.json',ranking);save('incidence.json',data.incidence);save('summary.json',summary);
  fs.writeFileSync(path.join(output,'report.md'),report(data)); console.log(JSON.stringify(summary));
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url))main();
