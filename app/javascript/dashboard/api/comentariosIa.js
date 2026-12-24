/* global axios */
import ApiClient from './ApiClient';
import { pollAiRequest } from '../helper/aiRequestPolling';

// Comentários que viram cliente (#2212): the comment care of one post (Seus
// posts, B1) or one ad (B2). Same screen, same payloads; only the target
// changes. Contract: docs/audit/2026-10-30-2212-contrato-api.md.
//
// - post: seus_posts/posts/:post_id/..., always with ?perfil=
// - ad:   crm/meta_ads_connection/ads/:ad_id/..., no perfil
//
// Painel: { network, private_available, care, message, para_quem, phrases,
// read_old, results, unanswered, older, to_see, hidden, modes, responders,
// agents, follow_available, delivery, invite_text, path_texts, button, file, queue: { waiting, retrying, hours, retried, missed } }. Cada item de to_see traz `can_send_private`
// (#3489): o servidor diz em quais comentários o botão "Mandar o privado" cabe; e `can_turn_on_private` (#4039): onde ligar o privado
// do cuidado resolve; `can_send_all`: quem o "Mandar para todos" alcança. `queue.first_send`: o pedido em andamento é o primeiro dessas
// pessoas.
const BASE = {
  post: id => `seus_posts/posts/${encodeURIComponent(id)}`,
  ad: id => `crm/meta_ads_connection/ads/${encodeURIComponent(id)}`,
};

const ESPERA_DO_ENSAIO_MS = 90 * 1000;

class ComentariosIaAPI extends ApiClient {
  constructor() {
    super('', { accountScoped: true });
  }

  // `this.url` ends with "/" (empty resource): the target path goes after it.
  targetUrl({ kind, id }) {
    const base = BASE[kind];
    if (!base) throw new Error(`comentariosIa: unknown target ${kind}`);
    return `${this.url}${base(id)}`;
  }

  // Only the post target is read through a profile.
  static params({ kind, perfil }) {
    return kind === 'post' ? { perfil } : {};
  }

  // #2520: the post of the care screen (post target only), under the care flags: { perfil, status, can_manage, post }.
  getPostDoCuidado(target) {
    return axios.get(`${this.targetUrl(target)}/cuidado/post`, {
      params: ComentariosIaAPI.params(target),
    });
  }

  getCuidado(target) {
    return axios.get(`${this.targetUrl(target)}/cuidado`, {
      params: ComentariosIaAPI.params(target),
    });
  }

  // { message, para_quem, phrases, status } → Painel. Com a escrita (#2458), também `escrita`: { temas,
  // assuntoProibido, tom } do passo 2; sem ela, o servidor não mexe nesses campos. `quem` (#3306): { modes, agent_id },
  // onde a IA responde e quem responde; sem ele, também não mexe. `entrega` (#3306): como o privado chega, { delivery,
  // invite_text, path_texts, button, file }, só o que muda (`file`: o blobId do upload; button e file nulos tiram).
  saveCuidado(
    target,
    { message, paraQuem, phrases, status, escrita, quem, entrega }
  ) {
    return axios.put(
      `${this.targetUrl(target)}/cuidado`,
      {
        message,
        para_quem: paraQuem,
        phrases,
        status,
        ...ComentariosIaAPI.escrita(escrita),
        ...quem,
        ...entrega,
      },
      { params: ComentariosIaAPI.params(target) }
    );
  }

  // { recebe: { author, text, network, written?, kept_for_owner? } | { sample: true }, nao: { author, text } | null,
  // dono: { author, text } | null, publico: { author, text, network, answer } | null }. `escrita` (#2458):
  // { assuntoProibido, tom }. `quem` (#3306): { modes, agent_id } e, com o privado, a `entrega` do
  // saveCuidado. `mensagem`: a que o dono está escrevendo.
  previa(target, { paraQuem, escrita, quem, mensagem }) {
    return axios.post(
      `${this.targetUrl(target)}/cuidado/previa`,
      {
        para_quem: paraQuem,
        message: mensagem,
        ...ComentariosIaAPI.escrita(escrita),
        ...quem,
      },
      { params: ComentariosIaAPI.params(target) }
    );
  }

  static escrita(escrita) {
    if (!escrita) return {};
    const { temas, assuntoProibido, tom } = escrita;
    return {
      ...(temas ? { temas } : {}),
      assunto_proibido: assuntoProibido || '',
      tom: tom || '',
    };
  }

  // Seus posts: o começo da mensagem do passo 1, escrito pela IA a partir da
  // legenda (uma vez por legenda). { status: 'ready', message } | 'no_offer' |
  // 'no_caption'; 422 ai_unavailable.
  rascunho(target) {
    return axios.post(`${this.targetUrl(target)}/cuidado/rascunho`, null, {
      params: ComentariosIaAPI.params(target),
    });
  }

  // "O que eu vi na foto" do passo 1 (#2454): o servidor lê a foto do post uma
  // vez. { status: 'ready', text, corrected } | 'no_image' | 'unavailable'.
  foto(target) {
    return axios.post(`${this.targetUrl(target)}/cuidado/foto`, null, {
      params: ComentariosIaAPI.params(target),
    });
  }

  // A correção do dono, que vale no lugar da leitura. Mesmo formato.
  corrigirFoto(target, correction) {
    return axios.put(
      `${this.targetUrl(target)}/cuidado/foto`,
      { correction },
      { params: ComentariosIaAPI.params(target) }
    );
  }

  // #3489: "Mandar o privado" num comentário que ficou com o dono. { queued: true } (202): o envio é do servidor, a tela lê o
  // Painel depois. Recusa: 422 { error } com o código que a tela explica.
  mandarPrivado(target, commentId) {
    return axios.post(
      `${this.targetUrl(target)}/cuidado/comentarios/${encodeURIComponent(commentId)}/privado`,
      null,
      { params: ComentariosIaAPI.params(target) }
    );
  }

  // #4010: "Tentar de novo" para todas as pessoas que a rede recusou (`can_retry` em to_see). { queued: n } (202): elas entram na
  // fila do servidor, e o Painel as mostra em `queue.retrying`.
  mandarDeNovo(target) {
    return axios.post(
      `${this.targetUrl(target)}/cuidado/mandar_de_novo`,
      null,
      { params: ComentariosIaAPI.params(target) }
    );
  }

  // #4039: a mensagem do privado para todas as pessoas que pediram o material (`can_send_all` em to_see), uma por pessoa. Mesma fila e
  // mesma resposta de `mandarDeNovo`; o Painel diz `queue.first_send`.
  mandarATodos(target) {
    return axios.post(
      `${this.targetUrl(target)}/cuidado/mandar_a_quem_pediu`,
      null,
      { params: ComentariosIaAPI.params(target) }
    );
  }

  // #4039: { promises }: a legenda promete mandar algo a quem comentar? Quem lê é a IA.
  promessa(target) {
    return axios.post(`${this.targetUrl(target)}/cuidado/promessa`, null, {
      params: ComentariosIaAPI.params(target),
    });
  }

  // Vender na conversa (#4010): começa a vender ou muda o texto → o Painel. `entry` é quem a tela disse que responderia o Direct. Com
  // `cuidado` (os campos do saveCuidado), o mesmo pedido também liga. `depois`: o servidor continua tentando sozinho (202).
  vender(target, { texto, entry, cuidado, depois }) {
    return axios.put(
      `${this.targetUrl(target)}/cuidado/venda`,
      {
        sells_text: texto,
        entry,
        ...(depois ? { later: true } : {}),
        ...(cuidado && {
          message: cuidado.message,
          para_quem: cuidado.paraQuem,
          phrases: cuidado.phrases,
          status: 'on',
          ...ComentariosIaAPI.escrita(cuidado.escrita),
          ...cuidado.quem,
          ...cuidado.entrega,
        }),
      },
      { params: ComentariosIaAPI.params(target) }
    );
  }

  // Para de vender → o Painel. O texto fica guardado, e quem responde o Direct continua lá.
  pararDeVender(target) {
    return axios.delete(`${this.targetUrl(target)}/cuidado/venda`, {
      params: ComentariosIaAPI.params(target),
    });
  }

  // "A conversa fica assim": { status: 'ready' | 'unavailable', person, reply, broken_link }. A IA escreve num job.
  exemploDaVenda(target, texto, signal) {
    return pollAiRequest(
      axios.post(
        `${this.targetUrl(target)}/cuidado/venda/exemplo`,
        { sells_text: texto },
        { params: ComentariosIaAPI.params(target), signal }
      ),
      { timeoutMs: ESPERA_DO_ENSAIO_MS, signal }
    );
  }

  // { queued }
  lerAntigos(target) {
    return axios.post(`${this.targetUrl(target)}/cuidado/ler_antigos`, null, {
      params: ComentariosIaAPI.params(target),
    });
  }

  // #3306: o agente que só responde comentários, criado a partir do post ou anúncio. Vai em FormData por causa do arquivo.
  // Sem `assuntoProibido`, vale o que o dono já tinha escrito no post.
  static agente({ nome, texto, assuntoProibido, perguntas, arquivo, ligar }) {
    const corpo = new FormData();
    if (nome) corpo.append('nome', nome);
    corpo.append('texto', texto || '');
    if (typeof assuntoProibido === 'string')
      corpo.append('assunto_proibido', assuntoProibido);
    (perguntas || []).forEach(pergunta =>
      corpo.append('perguntas[]', pergunta)
    );
    if (arquivo) corpo.append('arquivo', arquivo);
    if (ligar) corpo.append('ligar', 'true');
    return corpo;
  }

  // Como ele responderia, sem gravar nada: { status, do_post, arquivo_lido, assunto_proibido, exemplos: [{ author?, text,
  // network, answer, material? }] }; answer nulo fica com o dono (`material`: pediu o que o post promete, #4039); `status` diferente de 'ready' é o motivo de não haver exemplos.
  // `perguntas`: os exemplos do post sem comentário. São várias idas à IA: roda num job, e aqui se espera por ele.
  ensaiarAgente(target, dados) {
    return pollAiRequest(
      axios.post(
        `${this.targetUrl(target)}/cuidado/agente/ensaio`,
        ComentariosIaAPI.agente(dados),
        { params: ComentariosIaAPI.params(target) }
      ),
      { timeoutMs: ESPERA_DO_ENSAIO_MS }
    );
  }

  // { agente: { id, name }, ligou }. `ligar`: o post já fica com ele, só no comentário (tudo ou nada).
  criarAgente(target, dados) {
    return axios.post(
      `${this.targetUrl(target)}/cuidado/agente`,
      ComentariosIaAPI.agente(dados),
      { params: ComentariosIaAPI.params(target) }
    );
  }

  // { cuidados: [{ ad_id, care }] }: the care state of each ad (B2 badge).
  getCuidadosDosAnuncios() {
    return axios.get(`${this.url}crm/meta_ads_connection/cuidados`);
  }

  // Seus posts: os cuidados do perfil, para o selo e a faixa.
  // { cuidados: [{ post_id, care, network, results: { sent, replied } }] }
  getCuidados(perfil) {
    return axios.get(`${this.url}seus_posts/cuidados`, { params: { perfil } });
  }

  // "Pausar todos" / "Retomar todos" do perfil → a mesma lista.
  mudarTodos(perfil, status) {
    return axios.put(
      `${this.url}seus_posts/cuidados`,
      { status },
      { params: { perfil } }
    );
  }

  // { status, waiting, private_window }: só o que o servidor conta, sem IA (#2454).
  getResumo(target) {
    return axios.get(`${this.targetUrl(target)}/resumo`, {
      params: ComentariosIaAPI.params(target),
    });
  }
}

export default new ComentariosIaAPI();
