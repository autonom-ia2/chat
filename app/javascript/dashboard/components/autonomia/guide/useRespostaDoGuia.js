import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useEventListener } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { contextoAtual } from 'dashboard/composables/useContextoDaTela';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import {
  useAutonomiaGuideStore,
  motivoUtilizavel,
  fezAlgo,
  MAX_ANEXOS_POR_CONVERSA,
} from 'dashboard/store/modules/autonomiaGuide';
import { acoesFeitas, avisarContaMudou } from './contaMudou';
import { quando, useSubidaDeAnexos } from './useSubidaDeAnexos';
import {
  andamentoDaBusca,
  andamentoDoPedido,
  esperarBusca,
  esquecerAndamento,
  ouvirAndamento,
} from './andamentoDoGuia';

// #572 — o Guia responde num job, e a tela busca a resposta. Antes ela vinha da
// própria requisição, que o servidor mata aos 15 segundos: pergunta que pedia
// duas leituras morria com erro 500.
//
// A janela acompanha o TTL de uma hora do pedido no servidor, para a tela
// nunca desistir de uma resposta que ainda vai chegar.
//
// #4083 — com o cabo do painel vivo, o andamento e o fim chegam por ele, e a
// busca só confirma de vez em quando.
const ESPERA_ENTRE_BUSCAS = { semAviso: 1500, comAviso: 5000 };
const JANELA_DE_BUSCA_MS = 60 * 60 * 1000;
const PENDENTE = 'pending';
const PRONTO = 'done';

const ESPERA_DO_ESQUELETO_MS = 300;
const ESPERA_PARA_RELER_MS = 5000;
const MAIOR_ESPERA_PARA_RELER_MS = 60000;

// #861 — o que o balão mostrou de anexo, para a conversa reabrir igual.
const anexosDe = registro =>
  (registro?.anexos || []).map(({ nome, tipo }) => ({ nome, tipo }));

// O envio da pergunta (texto, voz e anexos), a busca da resposta e a conversa
// que está na tela (#4084). Tudo isto divide a mesma vez de pergunta
// (`requestSequence`), por isso mora junto.
//
// `aoPerguntar`: a pessoa mandou algo; o painel volta para a conversa.
// `aoContarExecucao`: o que o Guia fez no turno, para a tela que o embute.
// `aoDevolver`: o texto da mensagem que voltou para o campo.
export function useRespostaDoGuia({
  embutido,
  isEnabled,
  aoPerguntar,
  aoContarExecucao,
  aoDevolver,
}) {
  const { t } = useI18n();
  const route = useRoute();
  const accountId = useMapGetter('getCurrentAccountId');
  const store = useAutonomiaGuideStore();
  const { messages, arquivos } = store;

  const isSending = ref(false);
  // Há pergunta esperando resposta — desta instância ou de outra (#859: a conversa
  // embutida e o painel lateral são a mesma conversa). Nenhuma outra sai até ela.
  const ocupado = computed(() => isSending.value || Boolean(store.pendente()));

  // #895 — a mensagem de voz está virando texto; a resposta ainda não foi pedida.
  const transcrevendo = ref(false);
  // A mensagem do meio entra no pedido em curso: precisa que o servidor já o
  // tenha aceito. Antes disso o campo fica travado, como antes.
  const podeEscreverNoMeio = computed(
    () => Boolean(store.pendente()?.id) && !transcrevendo.value
  );
  // Os anexos que esperam no campo de digitar o próximo envio.
  const pendentes = computed(() => arquivos.filter(arquivo => !arquivo.turno));
  // Quantos anexos ainda cabem. O que falhou conta: pode subir de novo.
  const vagas = computed(() => MAX_ANEXOS_POR_CONVERSA - arquivos.length);
  // Há gravação de voz no campo: nenhuma outra mensagem sai até ela ser enviada
  // ou apagada — senão o áudio se perderia sem a pessoa pedir.
  const gravandoVoz = ref(false);
  // #861 — reabrindo a conversa guardada. O esqueleto só aparece se demorar:
  // abrir rápido não pisca uma tela de carregamento à toa.
  const abrindoConversa = ref(false);
  const mostrarEsqueleto = ref(false);
  const falhouAoAbrir = ref(false);
  // A conta cuja conversa atual já foi pedida: abrir e fechar o painel não pede
  // de novo, trocar de conta pede.
  let contaCarregada = null;

  // #4083 — o que o Guia está fazendo e já escreveu no pedido em curso.
  ouvirAndamento();
  const andamento = computed(() => andamentoDoPedido(store.pendente()?.id));

  // As perguntas que viraram comuns enquanto outra esperava resposta (a pessoa
  // escreveu bem quando o Guia terminava): a tela as busca depois, na ordem.
  // -> [{ id, pergunta, repetida }], com a mensagem que a pessoa repetiu quando o
  // desfecho dela já estava na conversa.
  const filaDepois = [];
  // A mensagem repetida, ou a que entrou no trabalho de outra aba, pode trazer um
  // pedido cujo desfecho já está na conversa. Se ele falhou, a falha desce para o fim
  // quando não sobra nada para buscar: nem na fila, nem a resposta que se perdeu no
  // caminho, que a pessoa busca dali.
  const proximaDaFila = () => {
    const indice = filaDepois.findIndex(
      ({ id }) => !messages.some(item => item.pedidoId === id)
    );
    if (indice >= 0) return filaDepois.splice(indice, 1)[0];
    const ultima = messages.findLast(
      m => m.message_type === 'assistant' && !m.aviso
    );
    if (ultima?.retomar) return null;
    filaDepois.splice(0).forEach(({ id, repetida }) => {
      if (repetida) store.levarFalhaAoFim(repetida, id);
    });
    return null;
  };
  // As mensagens de uma conversa que esperam anexo subir, ou a vez delas
  // (`enviarNaVez`): quais são, a promessa de quando todas tiverem saído e o que
  // as seguintes precisam das que já saíram, mesmo com outra conversa na tela.
  const novaSaida = () => ({
    esperando: new Set(),
    todas: Promise.resolve(),
    conversa: null,
    pedido: null,
    // O pedido que terminou -> o que uma destas abriu no lugar dele.
    sucessores: new Map(),
    arquivos: [],
    // Quando o servidor aceitou a última delas com anexo.
    aceito: Promise.resolve(),
  });
  // Fotos que terminam de subir juntas: um pedido por vez no servidor, porque o
  // seguinte precisa saber o que houve com o anterior. Só texto não espera: um
  // "pare" sai na hora. -> a função que passa a vez.
  const esperarAVez = async fila => {
    const anterior = fila.aceito;
    let passarAVez;
    fila.aceito = new Promise(resolve => {
      passarAVez = resolve;
    });
    await anterior;
    return passarAVez;
  };
  const atualDaFila = (fila, pedidoId) =>
    fila.sucessores.has(pedidoId)
      ? atualDaFila(fila, fila.sucessores.get(pedidoId))
      : pedidoId;
  let saindo = novaSaida();
  // Outra conversa na tela: a pergunta nova não espera as da anterior.
  const esquecerFila = () => {
    filaDepois.splice(0, filaDepois.length);
    saindo = novaSaida();
  };

  // As mensagens escritas no meio do trabalho, do envio até a tela saber o que
  // houve com cada uma (`resolverDoMeio`).
  // Também passa por aqui a que esperou os anexos subirem (`enviarNaVez`).
  // -> [{ registroId, texto, mostra, arquivos, vezes, conta, conversa, trabalhava,
  //       pedido, falhou }]
  const doMeio = [];

  // Quem desmonta o painel não quer mais a resposta.
  let desmontado = false;
  let requestSequence = 0;
  // Cada instância (o painel lateral e a conversa embutida numa tela) tem um
  // crachá; é com ele que ela segura e solta a pergunta pendente na store.
  const cracha = Symbol('guia');
  onBeforeUnmount(() => {
    desmontado = true;
    // A mensagem que espera a foto subir não fica presa a uma voz que parou aqui.
    isSending.value = false;
    // A conversa embutida é a mesma do painel lateral (#859): sair da tela não
    // apaga o que a pessoa conversou, ela continua no painel — e a pergunta que
    // ainda esperava resposta fica solta para o painel terminar de buscar.
    if (embutido) {
      store.soltarPendente(cracha);
      return;
    }
    // Solta o áudio e as miniaturas que estavam na memória do navegador.
    store.reset();
  });

  // Recursiva, e não um laço: cada busca espera a anterior, e a próxima só sai
  // depois do intervalo — nunca duas no ar ao mesmo tempo.
  //
  // Para sozinha quando a resposta deixou de interessar: o painel saiu da tela,
  // ou a pessoa trocou de conta. Sem isso a tela seguiria consultando por até
  // uma hora uma resposta que não ia mostrar a ninguém. -> null quando parou.
  const buscarResposta = async (
    id,
    requestAccount,
    requestId,
    desde = Date.now()
  ) => {
    const venceu = Date.now() - desde >= JANELA_DE_BUSCA_MS;
    if (
      venceu ||
      desmontado ||
      requestId !== requestSequence ||
      accountId.value !== requestAccount
    )
      // O prazo acabou sem resposta: o Guia pode estar trabalhando ainda.
      return venceu ? { perdida: true } : null;
    await esperarBusca(id, ESPERA_ENTRE_BUSCAS);
    if (
      desmontado ||
      requestId !== requestSequence ||
      accountId.value !== requestAccount
    )
      return null;
    const { data } = await AutonomiaGuideAPI.resposta(id);
    if (
      desmontado ||
      requestId !== requestSequence ||
      accountId.value !== requestAccount
    )
      return null;
    if (data.status !== PENDENTE) return data;
    andamentoDaBusca(id, data);
    return buscarResposta(id, requestAccount, requestId, desde);
  };

  // A falha fica ESCRITA na conversa. Antes era um aviso que sumia sozinho em
  // poucos segundos: quem olhava para a tela depois via a pergunta sem resposta
  // nenhuma, e não tinha como saber que devia tentar de novo.
  //
  // Leva o "Tentar de novo" com a pergunta do pedido que falhou. Sem ela (a
  // conversa reaberta no meio), vale a última pergunta da pessoa. `repetir: null`
  // é "sem botão": o Guia pode já ter feito o pedido, e repetir faria duas vezes.
  const ultimaPergunta = () =>
    store.messages.findLast(
      m => m.message_type === 'user' && !m.esperando && !m.naoEnviada
    )?.message?.content || null;

  // #4082 — o que o "Tentar de novo" manda. A resposta do fim de uma leitura em lote não
  // tem pergunta: repetir a última da pessoa faria outra coisa, e o que já foi lido serve.
  const perguntaDoPedido = id =>
    messages.some(m => m.pedidoDaPergunta === id || m.idDoEnvio === id)
      ? ultimaPergunta()
      : t('AUTONOMIA_GUIDE.REVISAO.RESPONDER');

  const avisarFalha = ({ repetir, ...extra }) =>
    store.addAssistantMessage({
      content: t('AUTONOMIA_GUIDE.ERROR'),
      repetir,
      semResposta: true,
      ...extra,
    });

  // O que o Guia fez neste turno vai para a tela que o embute (#859), e a conta
  // avisa quem precisa recarregar.
  const contarOQueFez = execucao => {
    if (!execucao) return;
    aoContarExecucao(execucao);
    const acoes = acoesFeitas(execucao);
    if (acoes.length) avisarContaMudou(acoes);
  };

  // A resposta ainda interessa: o painel está na tela, na mesma conta e na
  // mesma vez de pergunta.
  const aindaInteressa = (conta, vez) =>
    !desmontado && vez === requestSequence && accountId.value === conta;

  // Uma resposta que já chegou: entra na conversa, e a tela que embute o Guia
  // fica sabendo o que ele fez (#859).
  const entregarResposta = (data, pedidoId, pergunta = null) => {
    // A resposta fica antes das mensagens que a pessoa escreveu depois da última
    // rodada do Guia: elas viraram a pergunta seguinte.
    const antesDosPedidos = data.tardias || null;
    // O servidor manda `execucao` em todo desfecho em que o Guia mexeu na conta.
    // Aí não tem "Tentar de novo": o que ele fez está no cartão, com o desfazer,
    // e o aviso diz que fez — em vez de convidar a pedir outra vez.
    const execucao = data.execucao || null;
    // #4085 — os cartões de antes que esta resposta já atendeu.
    store.pararDePerguntar([
      ...(data.cartoes_respondidos || []),
      ...(data.acao?.no_lugar_de || []),
    ]);
    // A tarefa longa que o turno planejou (#936) e a revisão de conversas que ele
    // começou (#3158, B8b) também contam: repetir faria outra, e a revisão é paga.
    const tarefa = data.tarefa || null;
    const revisao = data.revisao || null;
    // #4253 — o cartão do que só a pessoa faz já resolve: pedir de novo não ajuda.
    const naConversa = data.na_conversa || null;
    const fez = fezAlgo(execucao) || Boolean(tarefa || revisao);
    const repetir = fez || naConversa ? null : pergunta || ultimaPergunta();
    const aviso = chave => {
      if (fez) return t('AUTONOMIA_GUIDE.DONE_NO_REPLY');
      return t(naConversa ? 'AUTONOMIA_GUIDE.NA_CONVERSA.SEM_FALA' : chave);
    };
    if (data.status !== PRONTO) {
      avisarFalha({
        antesDosPedidos,
        content: aviso('AUTONOMIA_GUIDE.ERROR'),
        repetir,
        execucao,
        tarefa,
        revisao,
        naConversa,
        pedidoId,
      });
      contarOQueFez(execucao);
    } else if (data.available && data.text) {
      const { id } = store.addAssistantMessage({
        antesDosPedidos,
        content: data.text,
        navigation: data.navigation || null,
        navigations: data.navigations || null,
        acao: data.acao || null,
        artigo: data.artigo || null,
        artigos: data.artigos || null,
        execucao,
        lembrancas: data.lembrancas || null,
        tarefa,
        graficos: data.graficos || null,
        revisao,
        naConversa,
        pedidoId,
      });
      store.acrescentarDaFila(data.da_fila || [], id);
      contarOQueFez(execucao);
    } else if (data.retido) {
      // O Guia está no ar, mas não devolveu resposta. Dizer "indisponível" faria
      // a pessoa achar que o produto caiu; o texto pede para perguntar de novo,
      // sem oferecer suporte (#914). O que ele já fez neste turno aparece mesmo
      // assim (#855): mudou a conta.
      // A ação proposta e as telas escolhidas vêm junto: sem elas a pessoa
      // perguntava de novo e o Guia relia tudo.
      const { id } = store.addAssistantMessage({
        antesDosPedidos,
        content: aviso('AUTONOMIA_GUIDE.WITHHELD'),
        navigation: data.navigation || null,
        navigations: data.navigations || null,
        acao: data.acao || null,
        artigos: data.artigos || null,
        execucao,
        tarefa,
        // #3158 — o número veio da ferramenta, não do modelo: o gráfico fica.
        graficos: data.graficos || null,
        revisao,
        naConversa,
        pedidoId,
        repetir,
        semResposta: true,
      });
      store.acrescentarDaFila(data.da_fila || [], id);
      contarOQueFez(execucao);
    } else {
      // Fora do ar fica escrito na conversa, como a falha: o aviso que sumia
      // sozinho deixava a pergunta sem resposta nenhuma para quem olhou depois.
      store.addAssistantMessage({
        antesDosPedidos,
        content: aviso('AUTONOMIA_GUIDE.UNAVAILABLE'),
        execucao,
        tarefa,
        revisao,
        naConversa,
        pedidoId,
        repetir,
        semResposta: true,
      });
      contarOQueFez(execucao);
    }
  };

  // Busca a resposta de um pedido que o servidor já aceitou. Se esta instância
  // sair da tela no meio, ela para — e a pergunta continua pendente na store,
  // solta, para o painel lateral adotar (#859).
  const acompanharResposta = async ({
    id,
    chave,
    requestAccount,
    requestId,
  }) => {
    const pergunta = store.perguntaPendente(chave);
    let data;
    try {
      data = await buscarResposta(id, requestAccount, requestId);
    } catch (error) {
      // A resposta se perdeu no caminho (rede). O pedido que já venceu (404) não
      // volta mais.
      data = { perdida: true, venceu: error?.response?.status === 404 };
    }
    if (requestId === requestSequence) isSending.value = false;
    if (!data || !aindaInteressa(requestAccount, requestId)) return;
    store.fecharPendente(chave);
    esquecerAndamento(id);
    // O Guia pode continuar trabalhando: o "Tentar de novo" volta a buscar a
    // resposta do MESMO pedido, em vez de mandar a pergunta outra vez.
    if (data.perdida) {
      avisarFalha({
        repetir: null,
        retomar: data.venceu ? null : { id, pergunta },
      });
    } else if (!data.junto_de) {
      // A que tem `junto_de` já foi respondida com outra.
      entregarResposta(data, id, pergunta);
    }
    // A pessoa escreveu durante o turno e o Guia não respondeu por ela: o Guia
    // já começou a pergunta seguinte, e a tela continua esperando por ela.
    const proxima = data.seguinte
      ? { id: data.seguinte, pergunta: store.textoDosPedidos(data.tardias) }
      : proximaDaFila();
    if (!proxima) return;
    const seguinte = store.abrirPendente(requestAccount, cracha);
    store.registrarPedidoPendente(seguinte, proxima.id, proxima.pergunta);
    requestSequence += 1;
    isSending.value = true;
    acompanharResposta({
      id: proxima.id,
      chave: seguinte,
      requestAccount,
      requestId: requestSequence,
    });
  };

  // Busca a resposta de um pedido que ninguém está acompanhando agora.
  const acompanharSozinho = (id, conta, pergunta) => {
    const chave = store.abrirPendente(conta, cracha);
    store.registrarPedidoPendente(chave, id, pergunta);
    requestSequence += 1;
    isSending.value = true;
    acompanharResposta({
      id,
      chave,
      requestAccount: conta,
      requestId: requestSequence,
    });
  };

  // Nada mais em curso: busca a resposta da pergunta que esperava na fila.
  const seguirFila = conta => {
    const proxima = proximaDaFila();
    if (proxima) acompanharSozinho(proxima.id, conta, proxima.pergunta);
  };

  // A tela embutida já saiu: o painel lateral busca a resposta (`adotarPendente`).
  // Uma de cada vez: a que acordou primeiro ocupa o lugar, e a outra espera de novo.
  const deixarParaOPainel = async (id, conta, pergunta) => {
    const { registroId, texto } = pergunta;
    if (store.temPendente()) {
      await quando(() => !store.temPendente());
      deixarParaOPainel(id, conta, pergunta);
      return;
    }
    const naTela = messages.some(item => item.id === registroId);
    const jaVeio = messages.some(item => item.pedidoId === id);
    if (accountId.value !== conta || !naTela || jaVeio) return;
    const chave = store.abrirPendente(conta, cracha);
    store.registrarPedidoPendente(chave, id, texto);
    store.soltarPendente(cracha);
  };

  // O que voltou das mensagens do meio vai para a conversa em que cada uma foi
  // escrita. Se a pessoa está em outra, espera ela voltar. Se a conversa reabriu
  // sem a mensagem, ela volta para a tela junto.
  const resolverDoMeio = () => {
    // O painel lateral que saiu apagou a conversa. A embutida é a mesma dele.
    if (desmontado && !embutido) return;
    const naTela = ({ registroId }) =>
      messages.some(item => item.id === registroId);
    const prontas = doMeio.filter(
      item =>
        (item.pedido || item.falhou) &&
        item.conta === accountId.value &&
        (naTela(item) ||
          (item.conversa && item.conversa === store.conversaAtual()))
    );
    prontas.forEach(item => {
      const { pedido, texto, conta } = item;
      doMeio.splice(doMeio.indexOf(item), 1);
      let { registroId } = item;
      if (!naTela(item)) {
        // A conversa reaberta já veio com ela. O envio que deu erro pode ter
        // chegado: aí o texto está lá tantas vezes quanto a pessoa escreveu.
        const jaVeio = pedido
          ? store.temPedido(pedido.id)
          : store.vezesQueEscreveu(texto) >= item.vezes;
        if (jaVeio) return;
        registroId = store.devolverPergunta(texto, {
          mostra: item.mostra,
          juntoDe: pedido?.junto_de,
          arquivos: item.arquivos,
          idDoEnvio: item.idDoEnvio,
        });
      }
      if (!pedido) {
        // O pedido anterior continua: a pessoa precisa saber que o "pare" não chegou.
        store.marcarNaoEnviada(registroId);
        return;
      }
      store.marcarEsperando(registroId, false);
      const respondida = store.subirParaAntesDaResposta(
        registroId,
        pedido.junto_de || pedido.id
      );
      const repetida = respondida ? registroId : null;
      if (pedido.junto_de) {
        store.marcarJunto(registroId, pedido.id, pedido.junto_de);
        // Entrou noutro pedido: o que estava em curso quando ela escreveu acabou. Se
        // a resposta dele já está na tela, ela fica antes dessa resposta.
        if (pedido.junto_de !== item.trabalhava && !respondida) {
          store.descerParaDepoisDaResposta(registroId);
        }
        // Pode ser o pedido de outra aba, que ninguém aqui está esperando.
        if (desmontado) {
          // O que estava em curso o painel lateral já adotou.
          if (!respondida && pedido.junto_de !== item.trabalhava)
            deixarParaOPainel(pedido.junto_de, conta, { registroId, texto });
          return;
        }
        filaDepois.push({ id: pedido.junto_de, pergunta: texto, repetida });
        if (!ocupado.value) seguirFila(conta);
      } else {
        // A primeira pergunta abre a conversa no servidor.
        if (pedido.conversa_id) store.definirConversa(pedido.conversa_id);
        if (!respondida) store.descerParaDepoisDaResposta(registroId);
        if (desmontado) {
          if (!respondida)
            deixarParaOPainel(pedido.id, conta, { registroId, texto });
          return;
        }
        filaDepois.push({ id: pedido.id, pergunta: texto, repetida });
        if (!ocupado.value) seguirFila(conta);
      }
    });
  };

  // #861 — a conversa da tela pode não existir mais no servidor: apagada em
  // outra aba ou pelo próprio Guia. O 404 dela não pode
  // virar "não consegui" para sempre: a pergunta abre uma conversa nova, levando
  // o que está na tela como histórico. Sem conversa aberta, o 404 é o Guia fora
  // do ar para a conta, e não se repete.
  const abrirPedidoNoServidor = async (payload, aindaNaTela) => {
    try {
      return await AutonomiaGuideAPI.chat(payload);
    } catch (error) {
      const conversaSumiu =
        error?.response?.status === 404 && Boolean(payload.conversaId);
      if (!conversaSumiu || !aindaNaTela()) throw error;
      store.definirConversa(null);
      return AutonomiaGuideAPI.chat({ ...payload, conversaId: null });
    }
  };

  // #934 — o que a pessoa vê na tela vai junto da pergunta. O × da etiqueta tira
  // só da próxima; na seguinte, a etiqueta volta.
  const telaAtual = computed(() => contextoAtual(route));
  const semTelaNaProxima = ref(false);
  const contextoDeAgora = () => ({
    routeContext: route.name,
    // #859 — o registro aberto (ex.: a automação 42); o servidor guarda só números.
    routeParams: { ...route.params },
    tela: semTelaNaProxima.value ? undefined : telaAtual.value,
  });
  // #4197 — a tela do toque de enviar o áudio, que ainda pode esperar o Guia terminar.
  let contextoDaVoz = null;
  const prenderTelaDaVoz = () => {
    contextoDaVoz = contextoDeAgora();
  };
  // Onde a pessoa está ao pedir. O pedido que espera para sair guarda o de quando foi
  // feito (`lugar`), e é esse que vai.
  const lugarDaPergunta = () => {
    const lugar = contextoDeAgora();
    semTelaNaProxima.value = false;
    return lugar;
  };
  watch(
    gravandoVoz,
    gravando => {
      if (!gravando) contextoDaVoz = null;
    },
    { flush: 'sync' }
  );
  // A mensagem que vai outra vez leva o que ia na primeira: a pessoa pode ter mudado de
  // tela, ou tirado a tela da pergunta (#4189).
  const contextoDa = (registro, guardado = null) =>
    store.contextoDaPergunta(registro.id, () => {
      const contexto = { ...(guardado || contextoDeAgora()) };
      // Tirada enquanto o áudio esperava a vez.
      if (semTelaNaProxima.value) contexto.tela = undefined;
      semTelaNaProxima.value = false;
      return contexto;
    });

  const requestReply = async (requestAccount, message, requestId, registro) => {
    const chave = store.abrirPendente(requestAccount, cracha);
    let pedido;
    try {
      ({ data: pedido } = await abrirPedidoNoServidor(
        {
          message,
          history: store.toHistory(),
          ...contextoDa(registro),
          arquivos: store.arquivosProntos(),
          conversaId: store.conversaAtual(),
          anexos: anexosDe(registro),
          pedidoId: registro.idDoEnvio,
        },
        () => store.pendenteAtivo(chave)
      ));
    } catch {
      // Não se sabe se a pergunta chegou ao servidor. A falha fica escrita na conversa, mesmo
      // que esta tela já tenha saído: a conversa é a mesma do painel lateral.
      if (store.pendenteAtivo(chave)) {
        avisarFalha({ repetir: message, idDoEnvio: registro.idDoEnvio });
      }
      store.fecharPendente(chave);
      if (requestId === requestSequence) isSending.value = false;
      if (aindaInteressa(requestAccount, requestId)) seguirFila(requestAccount);
      return;
    }
    // A primeira pergunta abre a conversa no servidor; as seguintes a continuam.
    // Vale mesmo que a tela embutida tenha saído: a conversa é a mesma (#859).
    if (pedido.conversa_id && store.pendenteAtivo(chave)) {
      store.definirConversa(pedido.conversa_id);
    }
    // O Guia já trabalhava nesta conversa, em outra aba (#4083): ele responde às
    // duas mensagens de uma vez, no pedido que estava em curso.
    if (pedido.junto_de)
      store.marcarJunto(registro?.id, pedido.id, pedido.junto_de);
    const id = pedido.junto_de || pedido.id;
    store.registrarPedidoPendente(chave, id, message);
    if (!aindaInteressa(requestAccount, requestId)) return;
    await acompanharResposta({
      id,
      chave,
      requestAccount,
      requestId,
    });
  };

  // #861 — a conversa reaberta tinha uma pergunta ainda sem resposta: o pedido
  // segue valendo no servidor (uma hora), e a tela volta a buscar. Ela entra
  // na store como pendente (#859): se esta tela sair, o painel lateral adota.
  const retomarPendente = (pedidoId, conta) => {
    const chave = store.abrirPendente(conta, cracha);
    // A pergunta dela é a última da conversa agora; depois podem vir outras.
    store.registrarPedidoPendente(chave, pedidoId, perguntaDoPedido(pedidoId));
    requestSequence += 1;
    isSending.value = true;
    acompanharResposta({
      id: pedidoId,
      chave,
      requestAccount: conta,
      requestId: requestSequence,
    });
  };

  // #4082 — a leitura em lote terminou, e o Guia já responde sem ninguém perguntar:
  // a conversa espera por ele, como numa pergunta. Com outra em curso, espera a vez.
  const acompanharConclusao = async id => {
    const conta = accountId.value;
    const conversa = store.conversaAtual();
    const jaVeio = () =>
      store.pendente()?.id === id || messages.some(m => m.pedidoId === id);
    const interessa = () =>
      !desmontado &&
      accountId.value === conta &&
      store.conversaAtual() === conversa &&
      !jaVeio();
    await quando(() => !ocupado.value || !interessa());
    if (!interessa()) return;
    // O painel lateral e a conversa embutida acordam juntos: o primeiro ocupa a vez.
    if (ocupado.value) {
      acompanharConclusao(id);
      return;
    }
    acompanharSozinho(id, conta, perguntaDoPedido(id));
  };

  const avisosDoTurno = () => ({
    fezSemResposta: t('AUTONOMIA_GUIDE.DONE_NO_REPLY'),
    sigaOCartao: t('AUTONOMIA_GUIDE.NA_CONVERSA.SEM_FALA'),
    retido: t('AUTONOMIA_GUIDE.WITHHELD'),
    falhou: t('AUTONOMIA_GUIDE.ERROR'),
    indisponivel: t('AUTONOMIA_GUIDE.UNAVAILABLE'),
    daLeitura: t('AUTONOMIA_GUIDE.REVISAO.RESPONDER'),
  });

  // #861 — põe uma conversa guardada na tela. `carregar` é a chamada à API (a
  // atual ou uma da lista). Falhou: `aoFalhar` decide o que a pessoa vê, e a
  // conversa que estava na tela continua lá.
  let aberturas = 0;
  const abrirConversa = async (carregar, aoFalhar) => {
    const conta = accountId.value;
    aberturas += 1;
    const abertura = aberturas;
    requestSequence += 1;
    const vez = requestSequence;
    // A pergunta que esperava resposta era da conversa que sai da tela (#859).
    const perguntaAnterior = store.pendente();
    if (perguntaAnterior) store.fecharPendente(perguntaAnterior.chave);
    isSending.value = false;
    transcrevendo.value = false;
    abrindoConversa.value = true;
    falhouAoAbrir.value = false;
    const esqueleto = setTimeout(() => {
      if (vez === requestSequence) mostrarEsqueleto.value = true;
    }, ESPERA_DO_ESQUELETO_MS);
    try {
      const { data } = await carregar();
      if (!aindaInteressa(conta, vez)) return;
      contaCarregada = conta;
      // Nenhuma conversa guardada: fica a tela de começo, com o que já estiver
      // no campo de digitar.
      if (!data?.id) return;
      // As perguntas na fila eram da conversa que sai, e estão guardadas nela.
      esquecerFila();
      const pendente = store.hidratar(data, avisosDoTurno());
      if (pendente) retomarPendente(pendente, conta);
    } catch {
      if (!aindaInteressa(conta, vez)) return;
      aoFalhar();
      // A conversa de antes continua na tela: a pergunta que esperava segue.
      seguirFila(conta);
    } finally {
      clearTimeout(esqueleto);
      // Só a última: com outra conversa ainda abrindo, a tela não é desta.
      if (accountId.value === conta && abertura === aberturas) {
        abrindoConversa.value = false;
        mostrarEsqueleto.value = false;
        resolverDoMeio();
      }
    }
  };

  // Ao abrir o painel, a conversa de antes volta. Quem já está conversando (o
  // painel foi só fechado e reaberto) não perde nada. A conversa embutida (página
  // de Automações, #859) começa limpa: não traz a conversa guardada de volta.
  const reabrirConversaAtual = () => {
    if (embutido) return;
    if (contaCarregada === accountId.value) return;
    if (messages.length > 0) {
      contaCarregada = accountId.value;
      return;
    }
    abrirConversa(
      () => AutonomiaGuideAPI.conversaAtual(),
      () => {
        falhouAoAbrir.value = true;
      }
    );
  };

  const abrirDoHistorico = id => {
    abrirConversa(
      () => AutonomiaGuideAPI.conversa(id),
      () => useAlert(t('AUTONOMIA_GUIDE.HISTORY.OPEN_FAILED'))
    );
  };

  // #4082 — a pessoa voltou ao painel muito depois de a leitura em lote terminar: a
  // resposta está guardada na conversa, que é relida uma vez (se a rede cair, tenta de
  // novo, cada vez mais devagar). A mensagem que não foi
  // enviada só existe nesta tela, e a releitura a apagaria.
  const relidas = new Set();
  const trazerDaLeitura = async (id, espera = ESPERA_PARA_RELER_MS) => {
    const conversa = store.conversaAtual();
    const falta = () =>
      !desmontado &&
      store.conversaAtual() === conversa &&
      !relidas.has(id) &&
      !messages.some(m => m.pedidoId === id || m.naoEnviada);
    if (!conversa || !falta()) return;
    await quando(() => !ocupado.value || !falta());
    if (ocupado.value || !falta()) return;
    relidas.add(id);
    abrirConversa(
      () => AutonomiaGuideAPI.conversa(conversa),
      () => {
        relidas.delete(id);
        if (espera < MAIOR_ESPERA_PARA_RELER_MS)
          setTimeout(() => {
            if (store.conversaAtual() === conversa)
              trazerDaLeitura(id, espera * 2);
          }, espera);
      }
    );
  };

  const avisarLimiteDeAnexos = () =>
    useAlert(t('AUTONOMIA_GUIDE.FILE.LIMIT', { max: MAX_ANEXOS_POR_CONVERSA }));

  // #857 — o arquivo fica na conversa. #895 — foto ganha miniatura, mostrada no
  // campo e depois no balão.
  const {
    recado,
    esquecerRecado,
    anexar: anexarArquivo,
    tentarDeNovo: subirDeNovo,
    prontosPara,
    devolver,
  } = useSubidaDeAnexos({
    store,
    vagas,
    avisarLimite: avisarLimiteDeAnexos,
  });

  // "Nova conversa" só esquece a conversa na tela: a anterior continua guardada
  // e aparece no histórico.
  const resetConversation = () => {
    requestSequence += 1;
    isSending.value = false;
    transcrevendo.value = false;
    falhouAoAbrir.value = false;
    contaCarregada = accountId.value;
    esquecerFila();
    esquecerRecado();
    store.reset();
  };

  // Apagou a conversa que estava aberta: o painel começa outra.
  const conversaApagada = id => {
    if (id === store.conversaAtual()) resetConversation();
  };

  // Abre a vez de uma pergunta: prende a conta e o número do pedido. Se a pessoa
  // trocar de conta antes da resposta, ela não cai na conversa da outra conta.
  // `sozinha`: a repetição sem toque não tira a pessoa da tela que ela está lendo.
  const abrirPedido = ({ sozinha = false } = {}) => {
    requestSequence += 1;
    if (!sozinha) aoPerguntar();
    // Perguntar depois de a conversa antiga não abrir começa uma nova.
    falhouAoAbrir.value = false;
    isSending.value = true;
    return { conta: accountId.value, pedido: requestSequence };
  };

  // #859 — pergunta que outra instância soltou ao sair da tela (a conversa
  // embutida). Quem estiver montado e na mesma conta termina de buscar a resposta.
  const adotarPendente = () => {
    if (desmontado || !isEnabled.value) return;
    const adotado = store.adotarPendente(accountId.value, cracha);
    if (!adotado) return;
    requestSequence += 1;
    isSending.value = true;
    acompanharResposta({
      id: adotado.id,
      chave: adotado.chave,
      requestAccount: accountId.value,
      requestId: requestSequence,
    });
  };

  watch(
    () => {
      const pendente = store.pendente();
      return pendente
        ? `${pendente.chave}:${pendente.id}:${!pendente.dono}`
        : '';
    },
    adotarPendente,
    { immediate: true }
  );

  const podeEnviar = () => {
    if (ocupado.value) {
      // Antes a segunda pergunta não fazia nada e não avisava nada.
      useAlert(t('AUTONOMIA_GUIDE.SENDING'));
      return false;
    }
    return true;
  };

  // O Guia aceita mensagem agora: está parado, ou trabalhando num pedido que o
  // servidor já conhece.
  const livre = () => Boolean(store.pendente()?.id) || !ocupado.value;

  // `fila`: as mensagens da mesma conversa que esperam sair (`novaSaida`).
  // `trabalhava`: o pedido em curso quando a pessoa enviou.
  const perguntarNaVez = async (registro, fila, trabalhava) => {
    const conta = accountId.value;
    const conversa = store.conversaAtual();
    const { id: registroId, message } = registro;
    const texto = message.content;
    const naTela = () => messages.some(item => item.id === registroId);
    const doEnvio = {
      registroId,
      texto,
      mostra: registro.texto,
      idDoEnvio: registro.idDoEnvio,
      arquivos: store.arquivosDaMensagem(registroId).map(item => ({ ...item })),
      trabalhava,
      vezes: store.vezesQueEscreveu(texto),
      conta,
      conversa,
      pedido: null,
      falhou: false,
    };
    const payload = {
      message: texto,
      ...contextoDa(registro),
      anexos: anexosDe(registro),
      pedidoId: registro.idDoEnvio,
    };
    const jaProntos = store.arquivosProntos();
    const anexos = prontosPara(registroId);
    // Com o Guia parado, as que ela escreveu antes saem primeiro.
    if (!trabalhava) await fila.todas;
    const { signedIds, falhou, recusados } = await anexos;
    doEnvio.arquivos.forEach((item, indice) => {
      item.signedId = signedIds[indice];
    });
    if (accountId.value !== conta) return;
    // Sem o campo desta tela, a mensagem fica como não enviada: o "Tentar de novo"
    // do painel a devolve ao campo dele.
    if (recusados.length && naTela() && !desmontado) {
      aoDevolver(devolver(registroId, recusados));
      return;
    }
    doEnvio.falhou = falhou || recusados.length > 0;
    if (!doEnvio.falhou) {
      // Fora da tela, o pedido em curso é de outra conversa.
      if (naTela()) await quando(livre);
      const passarAVez = signedIds.length ? await esperarAVez(fila) : () => {};
      if (accountId.value !== conta) {
        passarAVez();
        return;
      }
      const presente = naTela();
      doEnvio.conversa =
        conversa || fila.conversa || (presente ? store.conversaAtual() : null);
      const juntoDe = atualDaFila(
        fila,
        (presente && store.pendente()?.id) || trabalhava || fila.pedido
      );
      try {
        ({ data: doEnvio.pedido } = await abrirPedidoNoServidor(
          {
            ...payload,
            history: presente ? store.toHistory() : [],
            arquivos: [
              ...new Set([...jaProntos, ...fila.arquivos, ...signedIds]),
            ],
            conversaId: doEnvio.conversa,
            juntoDe,
          },
          naTela
        ));
        const { id, junto_de: entrouEm, conversa_id: aberta } = doEnvio.pedido;
        doEnvio.conversa = aberta || doEnvio.conversa;
        fila.conversa = doEnvio.conversa;
        // A repetida é de antes: o pedido em curso continua sendo o que era.
        if (!juntoDe || !doEnvio.pedido.repetida) {
          fila.pedido = entrouEm || id;
          if (juntoDe && fila.pedido !== juntoDe) {
            fila.sucessores.set(juntoDe, fila.pedido);
          }
        }
        fila.arquivos.push(...signedIds);
      } catch {
        doEnvio.falhou = true;
      }
      passarAVez();
    }
    doMeio.push(doEnvio);
    // Com uma conversa abrindo, quem resolve é a abertura, no fim dela.
    if (!abrindoConversa.value) resolverDoMeio();
  };

  // A mensagem entra na conversa na hora, e a pergunta sai quando pode: com os
  // anexos no servidor e, com o Guia parado, depois das que ainda esperam.
  //
  // Com o Guia trabalhando, entra no trabalho em curso: ele lê na próxima rodada
  // e decide o que fazer com ela — parar, mudar o caminho ou seguir. A resposta
  // continua sendo a do pedido em curso. Se ele terminou bem nessa hora, a
  // mensagem vira pergunta comum e a tela busca a resposta dela em seguida.
  const enviarNaVez = (registro, { sozinha = false } = {}) => {
    const trabalhava = store.pendente()?.id || null;
    // Como em `abrirPedido`: a conversa que ainda abria não toma o lugar desta.
    if (!trabalhava) requestSequence += 1;
    if (!sozinha) aoPerguntar();
    falhouAoAbrir.value = false;
    store.marcarEsperando(registro.id, true);
    const fila = saindo;
    fila.esperando.add(registro.id);
    const saida = perguntarNaVez(registro, fila, trabalhava).finally(() =>
      fila.esperando.delete(registro.id)
    );
    fila.todas = Promise.allSettled([fila.todas, saida]);
    return true;
  };

  // GuideComposer clears the field only when this returns true. Accept = the question is in the
  // thread, so return right away and let the reply load behind the loader; false keeps the text.
  // #895 — só anexos, sem texto, também vale: o balão mostra os anexos e o Guia
  // recebe uma frase padrão (o servidor não responde a pergunta vazia).
  // `repetida`: a falha cuja pergunta vai outra vez, na mesma mensagem da tela. O que está
  // no campo espera a próxima. `lugar`: `lugarDaPergunta` de quando ela pediu, se o pedido
  // esperou para sair.
  const sendMessage = (message, { repetida, sozinha, lugar } = {}) => {
    if (gravandoVoz.value) {
      useAlert(t('AUTONOMIA_GUIDE.VOICE.FINISH_FIRST'));
      return false;
    }
    const temTexto = Boolean(message?.trim());
    const levar = repetida ? [] : pendentes.value;
    if (!temTexto && !levar.length) return false;
    // O Guia trabalha, mas ainda não dá para entrar no trabalho dele.
    if (ocupado.value && !podeEscreverNoMeio.value) return podeEnviar();
    const conteudo = temTexto
      ? message
      : t('AUTONOMIA_GUIDE.FILE.DEFAULT_MESSAGE');
    const texto = temTexto ? message : '';
    const porNaConversa = ({ comTodos = false } = {}) =>
      (repetida && store.repetirPergunta(repetida.id)) ||
      store.addUserMessage(conteudo, {
        texto,
        semAnexos: Boolean(repetida),
        idDoEnvio: repetida?.idDoEnvio || undefined,
        comTodos,
        contexto: lugar,
      });
    const naVez =
      ocupado.value ||
      saindo.esperando.size > 0 ||
      levar.some(item => item.estado !== 'pronto');
    if (naVez)
      return enviarNaVez(porNaConversa({ comTodos: true }), { sozinha });
    const { conta, pedido } = abrirPedido({ sozinha });
    const registro = porNaConversa();
    requestReply(conta, conteudo, pedido, registro);
    return true;
  };

  // "Tentar de novo" da mensagem que não foi enviada: vai inteira, com os anexos.
  const reenviar = item => {
    if (ocupado.value && !podeEscreverNoMeio.value) {
      podeEnviar();
      return;
    }
    const registro = store.reenviar(item.id);
    if (registro) enviarNaVez(registro);
  };

  // "Tentar de novo": volta a buscar a resposta do pedido que se perdeu no
  // caminho, ou manda a pergunta outra vez quando o Guia não fez nada.
  const tentarDeNovo = (item, { sozinha = false } = {}) => {
    if (!item.retomar)
      return sendMessage(item.repetir, { repetida: item, sozinha });
    store.tirarFalha(item.id);
    acompanharSozinho(item.retomar.id, accountId.value, item.retomar.pergunta);
    return true;
  };

  // A internet voltou e a resposta tinha se perdido no caminho: ela vem sem o toque. A
  // que falhou no servidor espera a pessoa. Se o Guia ainda esperava uma ida que caiu,
  // gravava ou abria outra conversa, a busca fica para quando ele parar. O painel lateral
  // segue montado atrás da conversa embutida: ali quem busca é ela, que conta à página o
  // que o Guia fez, e ele só busca o que ela deixou ao sair.
  let internetVoltou = false;
  const parado = computed(
    () =>
      !ocupado.value &&
      !gravandoVoz.value &&
      !abrindoConversa.value &&
      (embutido || !route.meta?.guiaEmbutido)
  );
  const buscarPerdida = () => {
    if (!internetVoltou || !parado.value) return;
    internetVoltou = false;
    const ultima = messages.findLast(
      m => m.message_type === 'assistant' && !m.aviso
    );
    if (ultima?.retomar || (ultima?.repetir && ultima.idDoEnvio))
      tentarDeNovo(ultima, { sozinha: true });
  };
  useEventListener(window, 'online', () => {
    internetVoltou = true;
    buscarPerdida();
  });
  watch(parado, buscarPerdida);

  // #895 — a mensagem de voz vira texto aqui, e só com o texto o Guia é
  // chamado. Falhou: o balão mostra o erro e o "Tentar de novo"; nada é pedido.
  const transcreverMensagem = async (registro, conta, pedido) => {
    const ainda = () =>
      !desmontado && pedido === requestSequence && accountId.value === conta;
    transcrevendo.value = true;
    let texto = '';
    let erro = '';
    try {
      const { data } = await AutonomiaGuideAPI.transcrever(registro.voz.audio);
      texto = (data?.texto || '').trim();
    } catch (error) {
      erro = motivoUtilizavel(error?.response?.data?.error);
    }
    if (!ainda()) return;
    transcrevendo.value = false;
    if (!texto) {
      store.marcarVoz(registro.id, 'erro', {
        erro: erro || t('AUTONOMIA_GUIDE.VOICE.FAILED'),
      });
      isSending.value = false;
      seguirFila(conta);
      return;
    }
    if (!store.marcarVoz(registro.id, 'pronta', { texto })) return;
    requestReply(conta, texto, pedido, registro);
  };

  const enviarVoz = ({ audio, duracao }) => {
    if (!podeEnviar()) return false;
    const { conta, pedido } = abrirPedido();
    const registro = store.addUserMessage('', {
      voz: { audio, url: URL.createObjectURL(audio), duracao },
    });
    // Antes de o áudio virar texto: a pessoa pode mudar de lugar enquanto isso (#4197).
    contextoDa(registro, contextoDaVoz);
    transcreverMensagem(registro, conta, pedido);
    return true;
  };

  const tentarVozDeNovo = item => {
    if (item.voz?.estado !== 'erro') return;
    if (gravandoVoz.value) {
      useAlert(t('AUTONOMIA_GUIDE.VOICE.FINISH_FIRST'));
      return;
    }
    if (!podeEnviar()) return;
    const { conta, pedido } = abrirPedido();
    store.marcarVoz(item.id, 'transcrevendo');
    transcreverMensagem(item, conta, pedido);
  };

  // Trocou de conta: nada da conversa anterior fica na tela, e a resposta que
  // ainda chegar não interessa mais.
  const recomecar = () => {
    esquecerFila();
    requestSequence += 1;
    isSending.value = false;
    transcrevendo.value = false;
    falhouAoAbrir.value = false;
    abrindoConversa.value = false;
    mostrarEsqueleto.value = false;
    contaCarregada = null;
    esquecerRecado();
    store.reset();
  };

  return {
    // estado
    isSending,
    ocupado,
    transcrevendo,
    podeEscreverNoMeio,
    pendentes,
    vagas,
    gravandoVoz,
    abrindoConversa,
    mostrarEsqueleto,
    falhouAoAbrir,
    andamento,
    telaAtual,
    semTelaNaProxima,
    // conversa
    abrirConversa,
    reabrirConversaAtual,
    abrirDoHistorico,
    acompanharConclusao,
    trazerDaLeitura,
    resetConversation,
    conversaApagada,
    recomecar,
    // envio
    lugarDaPergunta,
    sendMessage,
    tentarDeNovo,
    enviarVoz,
    prenderTelaDaVoz,
    tentarVozDeNovo,
    reenviar,
    anexarArquivo,
    subirDeNovo,
    recado,
    esquecerRecado,
    avisarLimiteDeAnexos,
  };
}
