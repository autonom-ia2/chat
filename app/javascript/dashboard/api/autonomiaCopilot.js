/* global axios */
import ApiClient from './ApiClient';
import { pollAiRequest } from '../helper/aiRequestPolling';

const TEMPO_DA_RESPOSTA_MS = 24 * 60 * 1000;

// Agent-facing copilot for a live conversation (gated server-side by the kanban key).
class AutonomiaCopilotAPI extends ApiClient {
  constructor() {
    super('autonomia', { accountScoped: true });
  }

  // task: 'summarize' | 'draft' | 'rewrite' | 'refine'
  // draft/tone/instruction are used by rewrite/refine.
  // #1872: polling = { timeoutMs, signal } do pollAiRequest (opcional).
  run(conversationId, { task, draft, tone, instruction } = {}, polling = {}) {
    return pollAiRequest(
      axios.post(`${this.url}/conversations/${conversationId}/copilot`, {
        task,
        draft,
        tone,
        instruction,
      }),
      polling
    );
  }

  // #1872 — o copiloto está disponível para a conta (gates + chave da IA)? → { available }
  status() {
    return axios.get(`${this.url}/copilot/status`);
  }

  // #1872 — só o texto, sem conversa (e-mail novo da gaveta Escrever): task 'rewrite' | 'refine'.
  runText({ task, draft, tone, instruction } = {}, polling = {}) {
    return pollAiRequest(
      axios.post(`${this.url}/copilot/text`, {
        task,
        draft,
        tone,
        instruction,
      }),
      polling
    );
  }

  // V2.3 — list the account's internal/both agents selectable in the chat widget.
  listAgents(conversationId) {
    return axios.get(
      `${this.url}/conversations/${conversationId}/copilot/agents`
    );
  }

  // V2.3 — one chat turn against the selected agent.
  // history: [{ role: 'user' | 'assistant', content }]
  // #3198 — arquivos: signed_ids of the files attached in the thread (uploaded through the Guia's
  // endpoint, AutonomiaGuideAPI.enviarArquivo).
  // #4189 — pedidoId: o id sorteado para a mensagem. Repetida com o mesmo, volta a resposta que já saiu.
  // A busca para depois do tempo que a resposta leva (`Copilot.tempo_maximo`): se o servidor caiu no
  // meio, a tela manda a mensagem de novo em vez de esperar 30 minutos.
  chat(
    conversationId,
    { agentId, message, history, arquivos = [], pedidoId } = {}
  ) {
    return pollAiRequest(
      axios.post(`${this.url}/conversations/${conversationId}/copilot/chat`, {
        agent_id: agentId,
        message,
        history,
        arquivos,
        pedido_id: pedidoId,
      }),
      { timeoutMs: TEMPO_DA_RESPOSTA_MS }
    );
  }
}

export default new AutonomiaCopilotAPI();
