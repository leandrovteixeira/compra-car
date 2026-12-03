import {
  runConfiguratorDiscovery,
  type ConfiguratorBrowserPort,
  type ConfiguratorRunInput,
  type ConfiguratorRunResult,
} from "./configurator-driver";
import {
  assessSourceAccess,
  type SourcePolicy,
} from "./source-access-policy";

/**
 * Mandatory permission and host gate for any live configurator browsing.
 * Source policy must be explicitly reviewed; no default "public means allowed".
 * This is the only approved entrypoint for a future live BrowserPort.
 *
 * No network activity takes place until the policy and hostname checks pass.
 */
export async function runAuthorizedConfiguratorDiscovery(
  browser: ConfiguratorBrowserPort,
  input: ConfiguratorRunInput,
  policy: SourcePolicy,
): Promise<ConfiguratorRunResult> {
  if (!policy.sourceId.trim() || policy.officialDomains.length === 0) {
    throw new Error("CONFIGURATOR_POLICY_UNREGISTERED");
  }
  let host: string;
  try {
    const url = new URL(input.sourceUrl);
    if (url.protocol !== "https:" || url.username || url.password) {
      throw new Error("CONFIGURATOR_SOURCE_NOT_ALLOWED");
    }
    host = url.hostname.toLowerCase();
  } catch {
    throw new Error("CONFIGURATOR_SOURCE_NOT_ALLOWED");
  }
  if (!policy.officialDomains.some((allowed) => host === allowed.toLowerCase())) {
    throw new Error("CONFIGURATOR_POLICY_HOST_MISMATCH");
  }
  const assessment = assessSourceAccess(policy, "AUTOMATED_BROWSE");
  if (assessment.decision !== "ALLOW") {
    throw new Error("CONFIGURATOR_AUTOMATION_NOT_AUTHORIZED");
  }
  return runConfiguratorDiscovery(browser, input);
}

/**
 * Discovery metadata stays separate from browser permissions.
 * This helper produces a structured policy verdict for the flight-control UI.
 */
export function checkConfiguratorSourcePolicy(policy: SourcePolicy) {
  return {
    discovery: assessSourceAccess(policy, "DISCOVER"),
    facts: assessSourceAccess(policy, "READ_PUBLIC_FACTS"),
    browsing: assessSourceAccess(policy, "AUTOMATED_BROWSE"),
    bulk: assessSourceAccess(policy, "BULK_INGEST"),
  };
}
