-- Version the zero-provider FIPE investigation context, never official application evidence.
set local lock_timeout='2s';set local statement_timeout='8s';
do $patch$ declare d text;needle text;begin
 d:=pg_get_functiondef('bootsy_planner_v2.inspect_one_execution_evidence()'::regprocedure);
 needle:='and (a.decision->>''financialClass''=''PREFLIGHT_REQUIRED''';
 if position(needle in d)=0 then raise exception 'M44_FIPE_CONTEXT_INSPECTOR_DRIFT';end if;
 d:=replace(d,needle,'and ((a.goal=''FIPE'' and a.decision->>''capability''=''existing-fipe@V1'') or a.decision->>''financialClass''=''PREFLIGHT_REQUIRED''');
 needle:='j:=bootsy_planner_v2.read_candidate_request(o,p);';
 if position(needle in d)=0 then raise exception 'M44_FIPE_CONTEXT_BUILDER_DRIFT';end if;
 d:=replace(d,needle,needle||$branch$
  if j.job_type='FIPE_DISCOVERY' then
   if j.input->>'maximumProviderCalls' is distinct from '0' or j.input->>'maximumUsd' is distinct from '0'
    or nullif(j.input#>>'{s28Planner,evidenceVersion}','') is null then raise exception 'V2_FIPE_CONTEXT_INVALID';end if;
   j.input:=j.input||jsonb_build_object('hash',encode(sha256(convert_to(jsonb_build_array(o.entity_ref,j.input#>>'{s28Planner,evidenceVersion}')::text,'UTF8')),'hex'));
   rev:='FIPE_CONTEXT:'||(j.input->>'hash');
   proof:=jsonb_build_object('version','PLANNER_EVIDENCE_V1','semanticRevision',rev,
    'reference','canonical-fipe-context:'||(j.input->>'hash'),
    'entityKey',bootsy_planner_v2.canonical_json(jsonb_build_array(o.entity_ref->>'market',o.entity_ref->>'brand',o.entity_ref->>'kind',o.entity_ref->>'id')),
    'goals',jsonb_build_array(o.goal),'validatedFactsRevision',o.decision->>'factsRevision',
    'authority','UNKNOWN','snapshotDigest',null,'verifier','CURRENT_CANONICAL_FIPE_CONTEXT_V1','verdict','UNVERIFIED',
    'applicableModelYears',null,'purpose','INVESTIGATION_NOT_APPLICATION','applicationAuthorized',false,
    'capability','existing-fipe@V1','maximumProviderCalls',0,'maximumUsd',0,
    'requestEvidenceVersion',j.input#>>'{s28Planner,evidenceVersion}');
   st:='REQUEST_READY';why:='CANONICAL_FIPE_DISCOVERY_CONTEXT_READY';
  else
$branch$);
 needle:='st:=''REQUEST_READY'';why:=''BOUNDED_OFFICIAL_INVESTIGATION_VERIFIED'';';
 if position(needle in d)=0 then raise exception 'M44_FIPE_CONTEXT_VERIFIER_DRIFT';end if;
 d:=replace(d,needle,needle||E'\n'||'  end if;');
 execute d;
 d:=pg_get_functiondef('bootsy_planner_v2.build_execution_job(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions)'::regprocedure);
 needle:='j.job_type:=''FIPE_DISCOVERY'';';
 if position(needle in d)=0 then raise exception 'M44_FIPE_CONTEXT_ADMISSION_DRIFT';end if;
 d:=replace(d,needle,$admission$
  if o.decision->>'evidenceRevision' is distinct from ('FIPE_CONTEXT:'||encode(sha256(convert_to(
   jsonb_build_array(o.entity_ref,c->>'evidenceVersion')::text,'UTF8')),'hex'))
  then raise exception 'V2_FIPE_CANONICAL_READINESS_REQUIRED';end if;
  j.job_type:='FIPE_DISCOVERY';
$admission$);
 execute d;
end $patch$;
