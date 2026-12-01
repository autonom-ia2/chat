/* global axios */
import ApiClient from '../ApiClient';
import { pollAiRequest } from '../../helper/aiRequestPolling';

class AutonomiaAgentsAPI extends ApiClient {
  constructor() {
    super('autonomia/agents', { accountScoped: true });
  }

  // CRUD (get/show/create/update/delete) inherited from ApiClient.

  // `images` (optional) are base64 data-urls read inline by the model in this
  // turn only (multimodal). Empty/absent → identical to the text-only request.
  test(agentId, { message, history, images = [], documents = [] }) {
    return pollAiRequest(
      axios.post(`${this.url}/${agentId}/test`, {
        message,
        history,
        images,
        documents,
      })
    );
  }

  updateAvatar(agentId, avatar) {
    const formData = new FormData();
    formData.append('avatar', avatar);
    return axios.patch(`${this.url}/${agentId}/avatar`, formData, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
  }

  deleteAvatar(agentId) {
    return axios.delete(`${this.url}/${agentId}/avatar`);
  }

  suggest(agentId, { message, history }) {
    return pollAiRequest(
      axios.post(`${this.url}/${agentId}/suggest`, { message, history })
    );
  }

  analytics(agentId, { range = '7d' } = {}) {
    return axios.get(`${this.url}/${agentId}/analytics`, { params: { range } });
  }

  // #284 — conversations behind one Performance outcome (handled, handed_off, ...).
  // Same `{ meta, payload }` envelope as the reports drilldown.
  analyticsConversations(agentId, { range = '7d', metric } = {}) {
    return axios.get(`${this.url}/${agentId}/analytics/conversations`, {
      params: { range, metric },
    });
  }

  // G2 — instruction version history (metadata always; instruction text only for manual agents).
  getInstructionVersions(agentId) {
    return axios.get(`${this.url}/${agentId}/instruction_versions`);
  }

  restoreInstructionVersion(agentId, versionId) {
    return axios.post(
      `${this.url}/${agentId}/instruction_versions/${versionId}/restore`
    );
  }

  // Tema 14 (#1434) — who a helper agent helps and when to call it (behind the
  // account's Fase 2; 404 without it). PUT replaces the whole set; 422 carries
  // the reason in `error`.
  getAjuda(agentId) {
    return axios.get(`${this.url}/${agentId}/ajuda`);
  }

  updateAjuda(agentId, { principalIds, quando }) {
    return axios.put(`${this.url}/${agentId}/ajuda`, {
      principal_ids: principalIds,
      quando,
    });
  }

  // #2881 — the owner changes the lists of the ready-made model through the
  // agent: a draft that was reopened (no Builder conversation on screen) or,
  // after "Start", the agent that already answers (#2976: questions and
  // documents only). Same body and same errors as the conversation's PATCH
  // (buildThreads.mudarModeloPronto); the answer is the agent itself, with the
  // new `modelo_pronto` (draft) or `listas_do_ramo` (answering).
  mudarModeloPronto(agentId, listas) {
    return axios.patch(`${this.url}/${agentId}/modelo_pronto`, listas);
  }

  getTools(agentId) {
    return axios.get(`${this.url}/${agentId}/tools`);
  }

  createTool(agentId, tool) {
    return axios.post(`${this.url}/${agentId}/tools`, { tool });
  }

  updateTool(agentId, toolId, tool) {
    return axios.patch(`${this.url}/${agentId}/tools/${toolId}`, { tool });
  }

  deleteTool(agentId, toolId) {
    return axios.delete(`${this.url}/${agentId}/tools/${toolId}`);
  }

  testTool(agentId, toolId, params = {}) {
    return axios.post(`${this.url}/${agentId}/tools/${toolId}/test`, {
      params,
    });
  }
}

export default new AutonomiaAgentsAPI();
