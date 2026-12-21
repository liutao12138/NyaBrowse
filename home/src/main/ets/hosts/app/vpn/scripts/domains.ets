/**
 * Domain normalisation for the VPN's split tunneling.
 *
 * Split out of subscriptions.ets on purpose: the curated bodies and the
 * parse pipeline live there, while meowVpnHost only needs the normalisation
 * helpers. Keeping this file dependency-free lets both sides import it
 * without pulling in the whole subscription table.
 */

/**
 * Reduces one raw line to a bare domain: lowercases it, kills a scheme,
 * path, query or port, strips a leading wildcard or dot, and rejects
 * anything that is not a dotted hostname.
 *
 * @param raw The raw line as it appears in a body or as typed by a user.
 * @returns The bare domain, or '' when the line is unusable.
 */
export function bareDomainOf(raw: string): string {
  let line = raw.trim().toLowerCase();
  if (!line) {
    return '';
  }
  // Kill any scheme / path / query / port a user may have pasted in.
  line = line.replace(/^[a-z][a-z0-9+.-]*:\/\//, '');
  line = line.split('/')[0];
  line = line.split('?')[0];
  line = line.split(':')[0];
  // Kill a wildcard / leading dot.
  line = line.replace(/^\*\./, '').replace(/^\./, '').trim();
  if (!line || !line.includes('.')) {
    return '';
  }
  return line;
}

/**
 * Parses an inline body into a clean, de-duplicated domain list.
 *
 * @param body The one-domain-per-line body.
 * @returns The domain list, in file order.
 */
export function parseDomainList(body: string): string[] {
  const seen: Set<string> = new Set();
  const domains: string[] = [];
  for (const rawLine of body.split('\n')) {
    const domain = bareDomainOf(rawLine);
    if (domain && !seen.has(domain)) {
      seen.add(domain);
      domains.push(domain);
    }
  }
  return domains;
}

/**
 * Normalises a user-typed domain, so a freshly added entry lands in the
 * same shape as the curated ones.
 *
 * @param raw What the user typed.
 * @returns The cleaned domain, or '' when it is unusable.
 */
export function normalizeDomain(raw: string): string {
  return bareDomainOf(raw);
}

/**
 * Turns a bare domain into the ArkWeb bypass rule that matches it and every
 * subdomain of it: `*.example.com`.
 *
 * @param domain The bare domain.
 * @returns The wildcard rule.
 */
export function bypassRuleOf(domain: string): string {
  const bare = bareDomainOf(domain);
  return bare ? `*.${bare}` : '';
}