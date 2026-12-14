/* global axios */
import ApiClient from '../ApiClient';
import {
  TIPOS_DE_MATERIAL,
  extensaoDe,
} from 'dashboard/helper/tiposDeMaterial';

// Knowledge sources (RAG) for a given agent. The backend requires the params
// to be wrapped under `source` (`params.require(:source)`) with a valid
// `source_type` (link or one of TIPOS_DE_MATERIAL). File uploads go
// as a top-level multipart `file` alongside the wrapped `source[...]` keys.
// Infers the backend source_type from a file name extension, defaulting to
// `txt` for unknown/plain content (the backend re-validates the attachment).
const inferFileSourceType = name => {
  const ext = extensaoDe(name);
  return TIPOS_DE_MATERIAL.includes(ext) ? ext : 'txt';
};

class AutonomiaSourcesAPI extends ApiClient {
  constructor() {
    super('autonomia/agents', { accountScoped: true });
  }

  get(agentId) {
    return axios.get(`${this.url}/${agentId}/sources`);
  }

  getFile(agentId, sourceId) {
    return axios.get(`${this.url}/${agentId}/sources/${sourceId}/file`);
  }

  // `descriptor` is either { url } for a link or { file } for an upload. Both
  // are mapped to the backend contract (wrapped `source[...]` + top-level file).
  create(agentId, descriptor = {}) {
    const endpoint = `${this.url}/${agentId}/sources`;

    if (descriptor.file) {
      const formData = new FormData();
      // #1426 — `sourceType` explícito (a foto, na Fase 2) vence o tipo pela extensão.
      formData.append(
        'source[source_type]',
        descriptor.sourceType || inferFileSourceType(descriptor.file.name)
      );
      formData.append('source[reference]', descriptor.file.name);
      // saber/enviar group (backend gap #2). Sent when present; the backend
      // ignores it until the `kind` column exists.
      if (descriptor.kind) formData.append('source[kind]', descriptor.kind);
      // #3540 — "Mandar o resto em outro arquivo": o material lido em parte que este continua.
      if (descriptor.continuaDe)
        formData.append('source[continua_de]', descriptor.continuaDe);
      formData.append('file', descriptor.file);
      return axios.post(endpoint, formData);
    }

    return axios.post(endpoint, {
      source: {
        source_type: 'link',
        reference: descriptor.url,
        external_link: descriptor.url,
        ...(descriptor.kind && { kind: descriptor.kind }),
        // #3543 — "Ler as que faltaram": um site novo só com as páginas que ficaram de fora deste (utils/siteLido.js).
        ...(descriptor.continuaDe && { continua_de: descriptor.continuaDe }),
      },
    });
  }

  delete(agentId, sourceId) {
    return axios.delete(`${this.url}/${agentId}/sources/${sourceId}`);
  }

  // #3543 — `soAColada` (só site): true lê só a página colada ("Usar só a página que colei"); false volta ao site todo.
  resync(agentId, sourceId, { soAColada } = {}) {
    const endpoint = `${this.url}/${agentId}/sources/${sourceId}/resync`;
    if (soAColada === undefined) return axios.post(endpoint);
    return axios.post(endpoint, { so_a_colada: soAColada });
  }
}

export default new AutonomiaSourcesAPI();
