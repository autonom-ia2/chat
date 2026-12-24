import {
  computed,
  getCurrentScope,
  onScopeDispose,
  ref,
  toValue,
  triggerRef,
  watch,
} from 'vue';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import { comPrazo } from './comPrazo';
import { falaNoDirect, lendoAgora } from './filaDoCuidado';

// Comentários que viram cliente (#2212): o cuidado de um post (Seus posts, B1) ou de um anúncio (B2). Recebe o alvo
// { kind: 'post' | 'ad', id, perfil } (valor, ref ou getter; null não lê nada) e guarda o Painel do servidor. As escritas devolvem true
// quando valeram e false quando falharam: a tela decide o aviso. Contrato: docs/audit/2026-10-30-2212-contrato-api.md.
const ERRO_POR_STATUS = { 403: 'acesso', 404: 'sumiu' };

export const erroDaResposta = error =>
  ERRO_POR_STATUS[error?.response?.status] || 'rede';

// Os códigos que o servidor manda quando não deu para ler (no erro da leitura ou no `status` do Painel) e que a tela
// explica com texto próprio (CuidarComentarios). Os outros ficam sem motivo: a tela diz o genérico.
export const MOTIVOS = [
  'no_post',
  'no_inbox',
  'needs_login',
  'needs_permission',
  'not_connected',
  'ad_not_found',
  'meta_unavailable',
];
// "Tentar de novo" só no que passa sozinho (a Meta fora do ar, a rede, o código que a tela não conhece): o resto (sem
// post, sem caixa, sem login) não cura tentando.
const PASSAGEIROS = ['meta_unavailable'];
export const podeTentarDeNovo = codigo =>
  !codigo || !MOTIVOS.includes(codigo) || PASSAGEIROS.includes(codigo);
const conhecido = codigo => (MOTIVOS.includes(codigo) ? codigo : null);
export const motivoDaResposta = error =>
  conhecido(error?.response?.data?.error);

// O "para quem" do dono vai inteiro ao classificador: até 500 letras (o servidor recusa mais).
export const FOR_WHOM_LIMIT = 500;
// #2458: o assunto proibido e o pedido de tom, cada um numa frase (Crm::MetaAdsCommentCare::FRASE_DO_DONO_LIMIT).
export const FRASE_DO_DONO_LIMIT = 300;

// Por que uma escrita falhou, para a tela dizer o certo: 'acesso' (403), 'invalid_message' ou 'invalid_para_quem' (422
// do servidor, o texto não serve) ou 'rede' (o resto).
const ESCRITA_INVALIDA = [
  'invalid_message',
  'invalid_para_quem',
  'invalid_temas',
  'invalid_assunto_proibido',
  'invalid_tom',
  'invalid_agent',
  'invalid_delivery',
  'invalid_invite_text',
  'invalid_path_texts',
  'invalid_button',
  'invalid_file',
];
export const falhaDaEscrita = error => {
  if (error?.response?.status === 403) return 'acesso';
  const codigo = error?.response?.data?.error;
  return ESCRITA_INVALIDA.includes(codigo) ? codigo : 'rede';
};

// #4010: por que o "Começar a vender" não valeu. 'caiu' é nosso ou da Meta, e o servidor pode tentar de novo sozinho; 'sem_internet', a
// tela tenta quando ela voltar; 'mudou', outra atendente entrou no meio. O resto é o de toda escrita.
export const falhaDaVenda = error => {
  const { status, data } = error?.response || {};
  if (!status) return navigator.onLine ? 'caiu' : 'sem_internet';
  if (status >= 500 || data?.error === 'meta_unavailable') return 'caiu';
  if (data?.error === 'attendant_changed') return 'mudou';
  return falhaDaEscrita(error);
};

// #3489: por que o "Chamar no privado" foi recusado, para a tela dizer o certo e o que fazer. Os códigos do servidor que a tela
// explica (SEND_PRIVATE.ERRORS). Sem resposta nenhuma é 'rede'; 403, 'acesso'; 5xx, 'servidor'; o código que a tela não conhece,
// 'outro', com o genérico: nunca "confira a internet" para um erro que chegou do servidor.
const PRIVADO_RECUSADO = [
  'not_on',
  'no_private_mode',
  'too_old',
  'already_sent',
  'not_waiting',
  'private_unavailable',
  'ai_working',
  'comment_not_found',
  'needs_login',
  'needs_permission',
  'not_connected',
  'meta_unavailable',
  'in_progress',
];
export const falhaDoPrivado = error => {
  const resposta = error?.response;
  if (!resposta) return 'rede';
  if (resposta.status === 403) return 'acesso';
  if (resposta.status >= 500) return 'servidor';
  return PRIVADO_RECUSADO.includes(resposta.data?.error)
    ? resposta.data.error
    : 'outro';
};
// A conexão venceu ou perdeu a permissão: o Painel, lido de novo, traz o aviso que leva a conectar.
const DA_CONEXAO = ['needs_login', 'needs_permission', 'not_connected'];
// O comentário não está mais para o dono (respondido, apagado, privado já saiu): se ele sumiu da lista, o aviso fixo do topo diz;
// se continua, o cartão explica. Os outros códigos não dependem de o comentário ter saído.
const DO_COMENTARIO = [
  'not_waiting',
  'comment_not_found',
  'already_sent',
  'too_old',
];
// O envio roda no servidor, em segundos (com a Meta fora do ar, o job tenta de novo por até ~1 min): a tela lê o Painel de
// novo a cada ESPERA_DO_PRIVADO.cada ms. O job grava a hora em que terminou (`owner_tried_at`): mudou, o pedido acabou, e o
// que o comentário mostra agora é o resultado (saiu da lista, a Meta recusou, não pôde). Passado `ate` ms sem o job terminar,
// deixa de esperar e diz que ainda não conseguiu. `ate` fica acima da trava do servidor (90 s): quando o botão volta, o
// servidor aceita outro pedido.
export const ESPERA_DO_PRIVADO = { cada: 4000, ate: 100000 };

// #4010: o "Tentar de novo" para todos pode levar segundos ou, com o limite por hora da Meta, horas. A tela lê o Painel de novo
// depressa no começo e devagar depois; com gente só esperando a vez, sempre devagar: cada leitura vai à Meta.
export const ESPERA_DA_FILA = { cada: 10000, depressa: 12, devagar: 60000 };

// O mesmo alvo, comparado pelo que ele é (kind, id, perfil), não pela referência do objeto.
const chaveDo = alvo => (alvo ? `${alvo.kind}:${alvo.id}:${alvo.perfil}` : '');

export function useCuidado(alvo) {
  const painel = ref(null);
  const carregando = ref(false);
  // 'acesso' (403), 'sumiu' (404: sem a flag ou o post saiu do perfil) ou 'rede'.
  const erro = ref(null);
  // O código do servidor quando a leitura falhou por um motivo que a tela explica (MOTIVOS); senão, null.
  const motivo = ref(null);
  const salvando = ref(false);
  // Por que a última escrita falhou (ver falhaDaEscrita); null quando valeu.
  const falhaAoSalvar = ref(null);

  const target = () => toValue(alvo);

  // Trocar de alvo no meio de uma leitura: só a resposta da leitura mais nova vale, e o Painel do alvo anterior sai na
  // hora (a tela não mostra o post A enquanto lê o B, e nada do A é gravado no B). Ler de novo o mesmo alvo mantém o
  // Painel na tela. Sem alvo (a flag desligada, por exemplo), nada é lido.
  let leitura = 0;
  let lido = '';
  // A releitura ao fundo (lerSemErro) que ficou para trás não vale: outra leitura ou uma escrita veio depois dela.
  let releitura = 0;
  const carregar = async () => {
    if (!target()) return;
    leitura += 1;
    releitura += 1;
    const minha = leitura;
    if (chaveDo(target()) !== lido) {
      lido = chaveDo(target());
      painel.value = null;
    }
    carregando.value = true;
    erro.value = null;
    motivo.value = null;
    try {
      const { data } = await comPrazo(ComentariosIaAPI.getCuidado(target()));
      if (minha === leitura) painel.value = data;
    } catch (error) {
      if (minha === leitura) {
        erro.value = erroDaResposta(error);
        motivo.value = motivoDaResposta(error);
      }
    } finally {
      if (minha === leitura) carregando.value = false;
    }
  };

  // A resposta de uma escrita só entra no Painel se o alvo ainda é o mesmo.
  const escrever = async (chamada, porque = falhaDaEscrita) => {
    const deQuem = chaveDo(target());
    salvando.value = true;
    falhaAoSalvar.value = null;
    try {
      const { data } = await comPrazo(chamada());
      if (data && deQuem === lido) {
        releitura += 1;
        painel.value = data;
      }
      return true;
    } catch (error) {
      falhaAoSalvar.value = porque(error);
      return false;
    } finally {
      salvando.value = false;
    }
  };

  // Grava a mensagem, o "para quem", as frases, onde a IA responde e quem responde (`quem`) e como o privado chega
  // (`entrega`); `status` liga ('on') ou mantém o atual.
  const salvar = ({
    message,
    paraQuem,
    phrases,
    status,
    escrita,
    quem,
    entrega,
  }) =>
    escrever(() =>
      ComentariosIaAPI.saveCuidado(target(), {
        message,
        paraQuem,
        phrases,
        status: status || painel.value?.care,
        escrita,
        quem,
        entrega,
      })
    );

  // Pausar e voltar a cuidar regravam o que já está guardado, só com outro status.
  const mudarStatus = status =>
    escrever(() =>
      ComentariosIaAPI.saveCuidado(target(), {
        message: painel.value?.message,
        paraQuem: painel.value?.para_quem,
        phrases: painel.value?.phrases,
        status,
      })
    );
  const pausar = () => mudarStatus('paused');
  const voltar = () => mudarStatus('on');

  // #4010: começar a vender, mudar o texto e parar. O que falhou fica em `falhaAoSalvar` (falhaDaVenda).
  const vender = pedido =>
    escrever(() => ComentariosIaAPI.vender(target(), pedido), falhaDaVenda);
  const pararDeVender = () =>
    escrever(() => ComentariosIaAPI.pararDeVender(target()), falhaDaVenda);

  // O último passo do dono: comentários do post e o que a IA faria com cada um. Falha: null.
  // `escrita` (#2458): { assuntoProibido, tom }, só com a IA escrevendo. `quem` (#3306): { modes, agent_id } e,
  // com o privado, como ele chega (a `entrega` do salvar). `mensagem`: a que o dono está escrevendo, só com o privado.
  const previa = async (paraQuem, escrita, quem, mensagem) => {
    try {
      const { data } = await ComentariosIaAPI.previa(target(), {
        paraQuem,
        escrita,
        quem,
        mensagem,
      });
      return data;
    } catch {
      return null;
    }
  };

  // #4039: o post promete mandar algo a quem comentar? true ou false; null quando não deu para perguntar. Só serve para avisar.
  const promessa = async () => {
    try {
      const { data } = await comPrazo(ComentariosIaAPI.promessa(target()));
      return data?.promises === true;
    } catch {
      return null;
    }
  };

  // Passo 1: o começo da mensagem que a IA escreveu a partir da legenda do post. Só no post do Seus posts (o anúncio
  // abre vazio). Sem começo (o post não oferece nada, sem legenda ou a IA fora do ar): ''. Erro na ida (rede, 403,
  // 500) também dá '': o começo é ajuda, o campo vazio com o texto de sempre é o combinado, e o servidor registra a falha.
  const rascunho = async () => {
    if (target()?.kind !== 'post') return '';
    try {
      const { data } = await comPrazo(ComentariosIaAPI.rascunho(target()));
      return data?.status === 'ready' ? data.message || '' : '';
    } catch {
      return '';
    }
  };

  // Passo 1 (#2454): "O que eu vi na foto". A leitura e a correção do dono; falha na ida (rede, 403, 404 sem a flag): null,
  // e a tela diz que não conseguiu ver ou guardar, sem travar o passo.
  const lerOuNull = async chamada => {
    try {
      const { data } = await comPrazo(chamada());
      return data;
    } catch {
      return null;
    }
  };
  const foto = () => lerOuNull(() => ComentariosIaAPI.foto(target()));
  const corrigirFoto = texto =>
    lerOuNull(() => ComentariosIaAPI.corrigirFoto(target(), texto));

  // "Ler e mandar" os comentários que chegaram antes de ligar: o servidor põe na fila e o Painel é lido de novo.
  const lerAntigos = async () => {
    const valeu = await escrever(async () => {
      await comPrazo(ComentariosIaAPI.lerAntigos(target()));
      return { data: null };
    });
    if (valeu) await carregar();
    return valeu;
  };

  // #3489: o botão "Chamar no privado" do comentário que ficou com o dono. `privados` guarda, por comentário, o que a tela mostra:
  // { fase: 'enviando' | 'na_fila' | 'recusou' | 'saiu' | 'sumiu', antes, autor, network, erro, ate }.
  // - enviando: o pedido está indo; na_fila: aceito (202), e o Painel é lido de novo até o job terminar (`antes` é a hora do
  //   último pedido que o servidor mostrava quando o dono tocou);
  // - saiu: o comentário deixou a lista depois do pedido (o privado e a resposta saíram); sumiu: deixou a lista sem ser por
  //   este pedido (já respondido, apagado). Os dois ficam no aviso fixo do topo, que não morre com o cartão;
  // - recusou: o servidor recusou ou o pedido terminou sem sair; `erro` é o texto que a tela explica. Não esconde o botão: quem
  //   decide se ele aparece é `can_send_private`, lido do servidor a cada leitura.
  // A leitura de acompanhamento que falha não troca a lista por um erro: o Painel que está na tela fica.
  const privados = ref({});
  const guardarPrivado = (id, estado) => {
    const { [id]: _, ...resto } = privados.value;
    privados.value = estado ? { ...resto, [id]: estado } : resto;
  };
  const itemDe = id => painel.value?.to_see?.find(item => item.id === id);
  const naFila = () =>
    Object.keys(privados.value).filter(
      id => privados.value[id].fase === 'na_fila'
    );
  let relogio = null;
  const parar = () => {
    clearTimeout(relogio);
    relogio = null;
  };
  // Só a leitura completa decide o que o comentário virou: com a Meta fora do ar o servidor devolve a lista vazia, e no
  // anúncio das duas redes, só a de uma delas. Comentário que "sumiu" numa leitura assim não saiu nem foi apagado. O mesmo quando a Meta
  // falhou no meio da lista (#4059, `unread_recent`).
  const leituraCompleta = data =>
    data?.status === 'ready' &&
    data.unread_recent !== 'failed' &&
    Object.values(data.network_status || {}).every(
      status => status === 'ready'
    );
  // Com mais comentários recentes do que o teto da leitura ('limit'), só o que é mais novo que o último lido (`read_until`) se sabe que
  // deixou a lista: o mais velho pode só ter passado para depois do teto.
  const foiAlcancado = hora => {
    const { unread_recent: falta, read_until: ate } = painel.value || {};
    if (falta !== 'limit') return true;
    return Boolean(hora && ate) && new Date(hora) > new Date(ate);
  };
  const lerSemErro = async () => {
    const deQuem = chaveDo(target());
    releitura += 1;
    const minha = releitura;
    try {
      const { data } = await comPrazo(ComentariosIaAPI.getCuidado(target()));
      if (deQuem !== chaveDo(target()) || minha !== releitura) return false;
      painel.value = data;
      return leituraCompleta(data);
    } catch {
      // A próxima leitura tenta de novo; o Painel na tela continua valendo.
      return false;
    }
  };
  // O que o comentário mostra depois de o job terminar e ele continuar na lista: a Meta recusou, não deu para confirmar, ou o
  // pedido acabou sem sair.
  const ERRO_DO_KIND = {
    failed: 'meta_recusou',
    no_permission: 'meta_recusou',
    unsure: 'unsure',
  };
  // #4010: a conexão voltou. Quem ficou sem a mensagem por causa dela volta a ter o botão "Chamar no privado".
  const esquecerAConexao = () =>
    Object.keys(privados.value)
      .filter(id => DA_CONEXAO.includes(privados.value[id].erro))
      .forEach(id => guardarPrivado(id, null));
  const naFilaDoLimite = () => painel.value?.queue?.retrying || [];
  const acabou = (id, estado, item, completa) => {
    // #4010: bateu no limite por hora da Meta. Não saiu ainda: quem conta é o aviso da fila.
    if (!item && naFilaDoLimite().includes(id)) {
      guardarPrivado(id, null);
      return;
    }
    // Não se sabe se saiu (a leitura não veio inteira ou não chega até ele): a tela não diz que sim, e depois da espera não diz mais nada.
    if (!item && !(completa && foiAlcancado(estado.hora))) {
      if (Date.now() > estado.ate) guardarPrivado(id, null);
      return;
    }
    if (!item) {
      guardarPrivado(id, {
        fase: 'saiu',
        autor: estado.autor,
        network: estado.network,
      });
    } else if ((item.owner_tried_at || null) !== (estado.antes || null)) {
      guardarPrivado(id, {
        ...estado,
        fase: 'recusou',
        erro: ERRO_DO_KIND[item.kind] || 'nao_saiu',
      });
    } else if (Date.now() > estado.ate) {
      guardarPrivado(id, { ...estado, fase: 'recusou', erro: 'demorou' });
    }
  };
  let fechada = false;
  const acompanhar = () => {
    // A leitura em andamento quando a tela fechou não arma outra.
    if (relogio || fechada) return;
    relogio = setTimeout(async () => {
      relogio = null;
      if (!naFila().length) return;
      const completa = await lerSemErro();
      naFila().forEach(id =>
        acabou(id, privados.value[id], itemDe(id), completa)
      );
      if (naFila().length) acompanhar();
    }, ESPERA_DO_PRIVADO.cada);
  };
  // Recusado pelo servidor. O que o comentário deixou de ser (respondido, apagado, privado já saiu) lê o Painel de novo: o que
  // sumiu da lista vai para o aviso fixo; o que ficou diz o motivo no cartão, e o aviso some se o servidor já libera o botão de
  // novo (o estado guardado não esconde o botão de um comentário que voltou a valer). Os outros códigos ficam no cartão.
  const recusado = async (id, estado, codigo) => {
    guardarPrivado(id, { ...estado, fase: 'recusou', erro: codigo });
    if (!DO_COMENTARIO.includes(codigo)) return;
    const completa = await lerSemErro();
    const item = itemDe(id);
    if (!item && completa && foiAlcancado(estado.hora))
      guardarPrivado(id, { ...estado, fase: 'sumiu' });
    else if (item?.can_send_private) guardarPrivado(id, null);
  };
  const mandarPrivado = async id => {
    if (['enviando', 'na_fila'].includes(privados.value[id]?.fase))
      return false;
    const deQuem = chaveDo(target());
    const item = itemDe(id);
    const estado = {
      antes: item?.owner_tried_at || null,
      autor: item?.author,
      network: item?.network,
      hora: item?.created_time,
    };
    guardarPrivado(id, { ...estado, fase: 'enviando' });
    try {
      await comPrazo(ComentariosIaAPI.mandarPrivado(target(), id));
    } catch (error) {
      if (deQuem !== chaveDo(target())) return false;
      const codigo = falhaDoPrivado(error);
      // Outro toque (outra aba, outra pessoa) já pôs este pedido na fila: é o mesmo envio, a tela só o acompanha.
      if (codigo !== 'in_progress') {
        await recusado(id, estado, codigo);
        return false;
      }
    }
    if (deQuem !== chaveDo(target())) return true;
    guardarPrivado(id, {
      ...estado,
      fase: 'na_fila',
      ate: Date.now() + ESPERA_DO_PRIVADO.ate,
    });
    acompanhar();
    return true;
  };

  // Os pedidos por todos de uma vez, que o servidor põe na mesma fila: "Tentar de novo" para quem a rede recusou (#4010) e "Mandar para as
  // N pessoas" que pediram o material (#4039). `qual` diz de que botão é o estado; `erro`, o código que a tela explica (falhaDoPrivado).
  const PARADO = { indo: false, erro: null, qual: null };
  const deNovo = ref(PARADO);
  let relogioDaFila = null;
  let leiturasDaFila = 0;
  const pararDeOlharAFila = () => {
    clearTimeout(relogioDaFila);
    relogioDaFila = null;
  };
  const olharAFila = () => {
    pararDeOlharAFila();
    // #4059: com o agente lendo os comentários de antes de ligar, também: a tela mostra quem sobrou para a dona.
    const mandando =
      naFilaDoLimite().length > 0 || lendoAgora(painel.value) > 0;
    const esperando =
      painel.value?.care === 'on' && painel.value?.queue?.waiting > 0;
    if (!mandando) leiturasDaFila = 0;
    // A leitura em andamento quando a tela fechou não arma outra.
    if (fechada || !(mandando || esperando)) return;
    const espera =
      mandando && leiturasDaFila < ESPERA_DA_FILA.depressa
        ? ESPERA_DA_FILA.cada
        : ESPERA_DA_FILA.devagar;
    const agenteLendo = lendoAgora(painel.value) > 0;
    relogioDaFila = setTimeout(async () => {
      leiturasDaFila += 1;
      const antes = painel.value;
      if (!document.hidden) await lerSemErro();
      // O tempo do agente acabou, e nenhuma leitura chegou: a tela refaz a conta com o que já sabe, e quem ele não leu volta para a fila.
      if (agenteLendo && painel.value === antes && !lendoAgora(antes))
        triggerRef(painel);
      olharAFila();
    }, espera);
  };
  watch(painel, olharAFila);
  // Quem cada pedido por todos alcança.
  const ALCANCA = { mandarDeNovo: 'can_retry', mandarATodos: 'can_send_all' };
  // O servidor aceitou, e a leitura seguinte falhou: estas pessoas já estão na fila dele, e a tela as mostra assim até ler de novo.
  // Quantas são, é ele quem diz: a lista pode ter mudado entre a leitura e o toque.
  // `pedidas`: quem o botão alcançava no toque; o comentário que chegou depois não entra.
  const porNaFila = (pedidas, quantas) => {
    const { to_see: lista = [], queue } = painel.value || {};
    const vao = lista.filter(({ id }) => pedidas.includes(id));
    // Uma leitura que chegou durante o pedido já as tirou da lista.
    if (!vao.length) return;
    const antes = naFilaDoLimite();
    const novas = Array.from({ length: quantas }, (_, i) => vao[i]?.id).filter(
      id => !id || !antes.includes(id)
    );
    painel.value = {
      ...painel.value,
      to_see: lista.filter(item => !vao.includes(item)),
      queue: {
        ...queue,
        // Quem ainda está indo num pedido anterior continua na conta, uma vez só.
        retrying: [...antes, ...novas],
      },
    };
  };
  const pedirPorTodos = async qual => {
    if (deNovo.value.indo) return false;
    const deQuem = chaveDo(target());
    deNovo.value = { indo: true, erro: null, qual };
    let erroDoPedido = null;
    let naFilaDele = 0;
    const pedidas = (painel.value?.to_see || [])
      .filter(item => item[ALCANCA[qual]])
      .map(({ id }) => id);
    try {
      const { data } = await comPrazo(ComentariosIaAPI[qual](target()));
      naFilaDele = data.queued;
    } catch (error) {
      erroDoPedido = falhaDoPrivado(error);
    }
    if (deQuem !== chaveDo(target())) return false;
    // Outra pessoa já pediu, ou ninguém mais espera: a lista lida agora diz o que há.
    const caiu = DA_CONEXAO.includes(erroDoPedido);
    if (caiu || erroDoPedido === 'comment_not_found') erroDoPedido = null;
    const antes = painel.value;
    if (!erroDoPedido) await lerSemErro();
    if (deQuem !== chaveDo(target())) return false;
    if (!erroDoPedido && !caiu && painel.value === antes) {
      // Ninguém entrou na fila, e a tela não sabe por quê: diz que não saiu.
      if (naFilaDele) porNaFila(pedidas, naFilaDele);
      else erroDoPedido = 'meta_unavailable';
    }
    // A conexão falhou no toque e voltou na leitura: nada saiu, e a tela diz.
    if (caiu && painel.value?.status === 'ready')
      erroDoPedido = 'meta_unavailable';
    deNovo.value = { indo: false, erro: erroDoPedido, qual };
    return !erroDoPedido;
  };
  const mandarDeNovo = () => pedirPorTodos('mandarDeNovo');
  const mandarATodos = () => pedirPorTodos('mandarATodos');

  // #4059: o comentário que a pessoa acabou de responder sai da fila na hora, e não volta numa leitura atrasada. O que ela mostrou de novo sai
  // só dos escondidos: se ainda espera resposta, a releitura o põe na fila.
  const resolvidos = ref([]);
  // Quem esperava no Direct por causa deste comentário (#4010) sai pela fala: se escrever de novo, volta.
  const resolver = id => {
    const noDirect = (painel.value?.sale?.waiting || []).filter(
      ({ comment }) => comment?.comment_id === id
    );
    resolvidos.value = [...resolvidos.value, id, ...noDirect.map(falaNoDirect)];
  };
  // Voltou a esperar: "Ainda não falei" (#4010).
  const devolver = id => {
    resolvidos.value = resolvidos.value.filter(outro => outro !== id);
  };
  const mostrados = ref([]);
  const tirarDosEscondidos = id => {
    mostrados.value = [...mostrados.value, id];
  };
  const sem = (lista, ids) =>
    (lista || []).filter(({ id }) => !ids.value.includes(id));
  // #4010: quem espera no Direct, sem quem já foi respondido no comentário ou chamado no WhatsApp agora.
  const vendaNaTela = ({ sale }) =>
    sale && {
      sale: {
        ...sale,
        waiting: (sale.waiting || []).filter(
          pessoa => !resolvidos.value.includes(falaNoDirect(pessoa))
        ),
      },
    };
  const naTela = computed(
    () =>
      painel.value && {
        ...painel.value,
        to_see: sem(painel.value.to_see, resolvidos),
        hidden: sem(painel.value.hidden, mostrados),
        ...vendaNaTela(painel.value),
      }
  );

  watch(target, carregar, { immediate: true, deep: true });
  // Outro alvo: o que valia para o anterior sai, e nenhuma releitura pendente cai no novo.
  watch(
    () => chaveDo(target()),
    () => {
      parar();
      pararDeOlharAFila();
      privados.value = {};
      resolvidos.value = [];
      mostrados.value = [];
      deNovo.value = PARADO;
    }
  );
  if (getCurrentScope())
    onScopeDispose(() => {
      fechada = true;
      parar();
      pararDeOlharAFila();
    });

  return {
    painel,
    naTela,
    resolver,
    devolver,
    tirarDosEscondidos,
    carregando,
    erro,
    motivo,
    salvando,
    falhaAoSalvar,
    carregar,
    salvar,
    pausar,
    voltar,
    vender,
    pararDeVender,
    previa,
    promessa,
    rascunho,
    foto,
    corrigirFoto,
    lerAntigos,
    privados,
    mandarPrivado,
    esquecerAConexao,
    deNovo,
    mandarDeNovo,
    mandarATodos,
    relerSemErro: lerSemErro,
    foiAlcancado,
  };
}

// O resumo "O que tem nos comentários" (A2) do mesmo alvo: { status, waiting, private_window }. Desde o #2454 o servidor
// só conta (sem IA) e responde na hora: uma leitura por alvo, sem perguntar de novo. Falha de rede ou do servidor é
// `falhou`; o que a Meta não deixou ler (`needs_permission`, `meta_unavailable`) vem no `resumo`, e a tela diz que não
// deu. Trocar de alvo descarta a leitura anterior. Sem alvo, nada é lido.
export function useResumo(alvo) {
  const resumo = ref(null);
  const carregando = ref(false);
  const falhou = ref(false);

  const target = () => toValue(alvo);

  let leitura = 0;
  let lido = '';

  const carregar = async () => {
    if (!target()) return;
    leitura += 1;
    const minha = leitura;
    // Outro alvo, ou um resumo que não ficou pronto: some, e a tela mostra "carregando" de novo. O mesmo alvo pronto
    // fica na tela enquanto é relido (depois de responder um comentário, por exemplo).
    if (chaveDo(target()) !== lido || resumo.value?.status !== 'ready') {
      lido = chaveDo(target());
      resumo.value = null;
    }
    carregando.value = true;
    falhou.value = false;
    try {
      const { data } = await ComentariosIaAPI.getResumo(target());
      if (minha !== leitura) return;
      resumo.value = data;
    } catch {
      if (minha !== leitura) return;
      falhou.value = true;
    }
    carregando.value = false;
  };

  watch(target, carregar, { immediate: true, deep: true });
  if (getCurrentScope()) {
    onScopeDispose(() => {
      leitura += 1;
    });
  }

  return { resumo, carregando, falhou, carregar };
}
