/* global axios */
import CacheEnabledApiClient from './CacheEnabledApiClient';

class Inboxes extends CacheEnabledApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  // eslint-disable-next-line class-methods-use-this
  get cacheModelName() {
    return 'inbox';
  }

  getCampaigns(inboxId) {
    return axios.get(`${this.url}/${inboxId}/campaigns`);
  }

  deleteInboxAvatar(inboxId) {
    return axios.delete(`${this.url}/${inboxId}/avatar`);
  }

  getAgentBot(inboxId) {
    return axios.get(`${this.url}/${inboxId}/agent_bot`);
  }

  setAgentBot(inboxId, botId) {
    return axios.post(`${this.url}/${inboxId}/set_agent_bot`, {
      agent_bot: botId,
    });
  }

  syncTemplates(inboxId) {
    return axios.post(`${this.url}/${inboxId}/sync_templates`);
  }

  getMessageTemplates(inboxId, params = {}, config = {}) {
    return axios.get(`${this.url}/${inboxId}/message_templates`, {
      ...config,
      params,
    });
  }

  updateWhatsappBusinessManagementToken(inboxId, businessManagementToken) {
    return axios.put(
      `${this.url}/${inboxId}/whatsapp_business_management_token`,
      {
        business_management_token: businessManagementToken,
      }
    );
  }

  createCSATTemplate(inboxId, template) {
    return axios.post(`${this.url}/${inboxId}/csat_template`, {
      template,
    });
  }

  getCSATTemplateStatus(inboxId) {
    return axios.get(`${this.url}/${inboxId}/csat_template`);
  }

  analyzeCSATTemplateUtility(inboxId, template) {
    return axios.post(`${this.url}/${inboxId}/csat_template/analyze`, {
      template,
    });
  }

  resetSecret(inboxId) {
    return axios.post(`${this.url}/${inboxId}/reset_secret`);
  }

  enableWhatsappApiCampaigns(inboxId) {
    return axios.post(`${this.url}/${inboxId}/enable_whatsapp_api_campaigns`);
  }

  disableWhatsappApiCampaigns(inboxId) {
    return axios.delete(
      `${this.url}/${inboxId}/disable_whatsapp_api_campaigns`
    );
  }

  rotateHmacToken(inboxId) {
    return axios.post(`${this.url}/${inboxId}/rotate_hmac_token`);
  }

  enableWhatsappCalling(inboxId) {
    // A Meta responde em segundos; sem resposta em 30 s, a tela diz que não deu e oferece pedir de novo (#3669).
    return axios.post(
      `${this.url}/${inboxId}/enable_whatsapp_calling`,
      {},
      { timeout: 30000 }
    );
  }

  getWhatsappCallHours(inboxId) {
    return axios.get(`${this.url}/${inboxId}/whatsapp_call_hours`);
  }

  applyWhatsappCallHours(inboxId) {
    return axios.patch(`${this.url}/${inboxId}/whatsapp_call_hours`);
  }

  disableWhatsappCalling(inboxId) {
    return axios.post(`${this.url}/${inboxId}/disable_whatsapp_calling`);
  }

  setInboundCalls(inboxId, enabled) {
    return axios.post(`${this.url}/${inboxId}/set_inbound_calls`, {
      inbound_calls_enabled: enabled,
    });
  }

  setWhatsappCallbackPermission(inboxId, enabled) {
    return axios.post(
      `${this.url}/${inboxId}/set_whatsapp_callback_permission`,
      { enabled }
    );
  }

  // #3930: o servidor abre a página do site do canal e diz se o código do chat está lá. Pedir e consultar devolvem `estado`.
  conferirSite(inboxId) {
    return axios.post(`${this.url}/${inboxId}/conferencia_do_site`);
  }

  conferenciaDoSite(inboxId) {
    return axios.get(`${this.url}/${inboxId}/conferencia_do_site`);
  }

  // #4012: as perguntas prontas do Direct do Instagram. Todos devolvem o estado; `conferir` lê o Instagram antes.
  perguntasDoInstagram(inboxId) {
    return axios.get(`${this.url}/${inboxId}/instagram_perguntas`);
  }

  conferirPerguntasDoInstagram(inboxId) {
    return axios.post(`${this.url}/${inboxId}/instagram_perguntas/conferir`);
  }

  // Com `outrasQueNao`, a IA escreve outras e devolve em `escritas`, sem guardar.
  escreverPerguntasDoInstagram(inboxId, outrasQueNao = []) {
    return axios.post(`${this.url}/${inboxId}/instagram_perguntas/escrever`, {
      outras_que_nao: outrasQueNao,
    });
  }

  publicarPerguntasDoInstagram(inboxId, perguntas) {
    return axios.put(`${this.url}/${inboxId}/instagram_perguntas`, {
      perguntas,
    });
  }

  ficarComAsDoInstagram(inboxId) {
    return axios.post(`${this.url}/${inboxId}/instagram_perguntas/ficar`);
  }

  // vistas: as que a pessoa viu ao confirmar.
  tirarPerguntasDoInstagram(inboxId, vistas) {
    return axios.delete(`${this.url}/${inboxId}/instagram_perguntas`, {
      data: { vistas },
    });
  }

  // #4012: o link do Direct e a mensagem de quem chega por ele. Copiar e trocar dizem ao servidor qual @ foi junto.
  linkDoInstagram(inboxId) {
    return axios.get(`${this.url}/${inboxId}/instagram_link`);
  }

  salvarMensagemDoLink(inboxId, mensagem) {
    return axios.put(`${this.url}/${inboxId}/instagram_link`, { mensagem });
  }

  copiouLinkDoInstagram(inboxId, arroba) {
    return axios.post(`${this.url}/${inboxId}/instagram_link/copiado`, {
      arroba,
    });
  }

  trocouLinkDoInstagram(inboxId, arroba) {
    return axios.post(`${this.url}/${inboxId}/instagram_link/trocado`, {
      arroba,
    });
  }

  setCallRecording(inboxId, { recordingEnabled, transcriptionEnabled }) {
    return axios.post(`${this.url}/${inboxId}/set_call_recording`, {
      recording_enabled: recordingEnabled,
      transcription_enabled: transcriptionEnabled,
    });
  }

  setCallRouting(
    inboxId,
    {
      ringStrategy,
      ringStepSeconds,
      assigneeRingsFirst,
      callCooldownSeconds,
      businessHoursCallsEnabled,
    }
  ) {
    return axios.patch(`${this.url}/${inboxId}/call_routing`, {
      ring_strategy: ringStrategy,
      ring_step_seconds: ringStepSeconds,
      assignee_rings_first: assigneeRingsFirst,
      call_cooldown_seconds: callCooldownSeconds,
      business_hours_calls_enabled: businessHoursCallsEnabled,
    });
  }

  // kind: 'greeting' | 'unanswered'; only 'unanswered' carries a ring time
  setCallAnnouncement(inboxId, kind, { enabled, message, timeoutSeconds }) {
    return axios.patch(`${this.url}/${inboxId}/call_announcements/${kind}`, {
      enabled,
      message,
      timeout_seconds: timeoutSeconds,
    });
  }
}

export default new Inboxes();
