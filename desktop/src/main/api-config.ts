declare const __EGDATA_API_KEY__: string | undefined

export const DEFAULT_EGDATA_API_BASE_URL = 'https://api.egdata.app'

export function toV1BaseUrl(baseUrl?: string): string {
  const normalized = (baseUrl?.trim() || DEFAULT_EGDATA_API_BASE_URL).replace(/\/+$/, '')
  return normalized.endsWith('/v1') ? normalized : `${normalized}/v1`
}

export function resolveEgdataApiKey(
  explicitApiKey?: string,
  environment: NodeJS.ProcessEnv = process.env,
): string {
  const buildTimeKey = typeof __EGDATA_API_KEY__ === 'string' ? __EGDATA_API_KEY__ : ''
  return (
    explicitApiKey?.trim() ||
    environment.EGDATA_API_KEY?.trim() ||
    environment.V1_API_KEY?.trim() ||
    buildTimeKey.trim() ||
    ''
  )
}

export function buildEgdataV1Headers(
  baseHeaders: Record<string, string>,
  apiKey?: string,
): Headers {
  const headers = new Headers(baseHeaders)
  const trimmed = apiKey?.trim()
  if (trimmed) {
    if (trimmed.startsWith('egm_') || trimmed.startsWith('egw_')) {
      headers.set('Authorization', `Bearer ${trimmed}`)
    } else {
      headers.set('X-API-Key', trimmed)
    }
  }
  return headers
}
