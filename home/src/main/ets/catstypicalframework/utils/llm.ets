/**
 * A minimal OpenAI-compatible chat completion client.
 *
 * "Keyless" in practice: the endpoint, model and API key are settings
 * (#99 / #100 / #101), so an empty key works fine against a local proxy
 * (Ollama, LM Studio, a corporate gateway) or any endpoint that does not
 * require auth. Only the Authorization header is attached when a key is set.
 *
 * Used by reader mode to summarise the article (see MeowReader.ets), and
 * reusable for any future "ask the AI about this page" feature.
 */

import { http } from '@kit.NetworkKit';
import lazy { meow, meowLevel } from './catsLogger';
import { getMySettings } from '../../components/settings';

/** The request body of a chat completion. */
interface meowLlmChatMessage {
  role: string;
  content: string;
}

/** The assistant message of a chat completion response. */
interface meowLlmResponseMessage {
  content?: string;
}

/** One choice of a chat completion response. */
interface meowLlmResponseChoice {
  message?: meowLlmResponseMessage;
}

/** The error field of a chat completion response. */
interface meowLlmResponseError {
  message?: string;
}

/** The response we parse back (OpenAI shape, extra fields tolerated). */
interface meowLlmChatResponse {
  choices?: meowLlmResponseChoice[];
  error?: meowLlmResponseError;
}

/**
 * The chat completion endpoint base (e.g. https://api.openai.com/v1).
 * @returns The endpoint base, without the trailing slash.
 */
export function llmEndpoint(): string {
  try {
    const v = getMySettings().settingsData[99].value as string;
    return v ? v.replace(/\/+$/, '') : '';
  } catch (e) {
    return '';
  }
}

/**
 * The chat completion model name.
 */
export function llmModel(): string {
  try {
    const v = getMySettings().settingsData[100].value as string;
    return v || '';
  } catch (e) {
    return '';
  }
}

/**
 * The API key. May be empty (keyless endpoints / local proxies).
 */
export function llmApiKey(): string {
  try {
    const v = getMySettings().settingsData[101].value as string;
    return v || '';
  } catch (e) {
    return '';
  }
}

/**
 * Whether the LLM is configured at all (endpoint + model).
 */
export function llmConfigured(): boolean {
  return llmEndpoint().length > 0 && llmModel().length > 0;
}

/**
 * Sends one chat completion request. Resolves with the assistant message
 * content; rejects on transport / parse errors.
 * @param messages The conversation so far.
 * @returns The assistant's reply text.
 */
export function llmChatCompletion(messages: meowLlmChatMessage[]): Promise<string> {
  const endpoint = llmEndpoint();
  const model = llmModel();
  const key = llmApiKey();
  if (!endpoint || !model) {
    return Promise.reject(new Error('LLM not configured (endpoint / model)'));
  }

  const httpRequest = http.createHttp();
  const url = `${endpoint}/chat/completions`;
  const headers: Record<string, string> = { 'Content-Type': 'application/json' };
  if (key) {
    headers['Authorization'] = `Bearer ${key}`;
  }

  return new Promise<string>((resolve, reject) => {
    httpRequest.request(url, {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: JSON.stringify({ model: model, messages: messages, stream: false }),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 60000, // Summaries can be slow.
    }, (err, data) => {
      try { httpRequest.destroy(); } catch (e) { /* ignore */ }
      if (err) {
        reject(new Error(`LLM request failed: ${err.message}`));
        meow(`llmChatCompletion: ${err.message}`, 'llm', meowLevel.ERROR);
        return;
      }
      const code = data?.responseCode ?? 0;
      if (code < 200 || code >= 300) {
        reject(new Error(`LLM bad response: ${code}`));
        meow(`llmChatCompletion: bad response ${code}`, 'llm', meowLevel.ERROR);
        return;
      }
      try {
        const parsed = JSON.parse(data?.result as string) as meowLlmChatResponse;
        const content = parsed?.choices?.[0]?.message?.content;
        if (content === undefined || content === null || content === '') {
          const errMsg = parsed?.error?.message || 'empty completion';
          reject(new Error(`LLM empty completion: ${errMsg}`));
          meow(`llmChatCompletion: empty completion (${errMsg})`, 'llm', meowLevel.ERROR);
          return;
        }
        resolve(content.trim());
      } catch (e) {
        reject(new Error(`LLM parse failed: ${e}`));
        meow(`llmChatCompletion: parse failed: ${e}`, 'llm', meowLevel.ERROR);
      }
    });
  });
}

/**
 * Convenience: summarise a text block.
 * @param title The article title (may be empty).
 * @param text The article text (already stripped of HTML).
 * @param maxChars How much text to send (the rest is truncated).
 * @returns The summary.
 */
export function llmSummarize(title: string, text: string, maxChars: number = 6000): Promise<string> {
  const truncated = text.length > maxChars ? text.slice(0, maxChars) + ' …' : text;
  const userPrompt = title
    ? `Title: ${title}\n\nSummarize the following article in 3-5 bullet points, in the same language as the article:\n\n${truncated}`
    : `Summarize the following article in 3-5 bullet points, in the same language as the article:\n\n${truncated}`;
  return llmChatCompletion([
    { role: 'system', content: 'You are a concise summarizer. Output only the summary, no preamble.' },
    { role: 'user', content: userPrompt },
  ]);
}