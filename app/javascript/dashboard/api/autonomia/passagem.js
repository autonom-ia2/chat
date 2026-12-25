/* global axios */
import ApiClient from '../ApiClient';

// #4229 — para quem vai a conversa quando o agente não sabe. A forma da resposta está em
// Autonomia::Agents::PassagemDoAgente#leitura.
class AutonomiaPassagemAPI extends ApiClient {
  constructor() {
    super('autonomia/agents', { accountScoped: true });
  }

  ler(agentId) {
    return axios.get(`${this.url}/${agentId}/passagem`);
  }

  // `userId` null: alguém da equipe.
  escolher(agentId, userId = null) {
    return axios.put(`${this.url}/${agentId}/passagem`, { user_id: userId });
  }

  // O agente de IA que já recebe em parte dos canais, nos outros também.
  manter(agentId) {
    return axios.put(`${this.url}/${agentId}/passagem`, { manter: true });
  }
}

export default new AutonomiaPassagemAPI();
