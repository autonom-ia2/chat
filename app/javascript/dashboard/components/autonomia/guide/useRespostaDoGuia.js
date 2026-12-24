import { computed, onBeforeUnmount, ref, watch } from 'vue';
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
// A janela acompanha o TTL de 30 minutos do pedido no servidor, para a tela
// nunca desistir de uma resposta que ainda vai chegar.
//
// #4083 — com o cabo do painel vivo, o andamento e o fim chegam por ele, e a
// busca só confirma de vez em quando.
const ESPERA_ENTRE_BUSCAS = { semAviso: 1500, comAviso: 5000 };
const JANELA_DE_BUSCA_MS = 30 * 60 * 1000;
const PENDENTE = 'pending';
const PRONTO = 'done';

const ESPERA_DO_ESQUELETO_MS = 300;

// #861 — o que o balão mostrou de anexo, para a conversa reabrir igual.
const anexosDe = registro =>
  (registro?.anexos || []).map(({ nome, tipo }) => ({ nome, tipo }));

// O envio da pergunta (texto, voz e anexos), a busca da resposta e a conversa
// que está na tela (#4084). Tudo isto divide a mesma vez de pergunta
// (`requestSequence`), por isso mora junto.
//
// `aoPerguntar`: a pessoa mandou algo; o painel volta para a conversa.
// `aoContarExecucao`: o que o Guia fez no turno, para a tela que o embute.
export function useRespostaDoGuia({
  embutido,
  isEnabled,
  aoPerguntar,
  aoContarExecucao,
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
  // Quantos anexos ainda cabem: o que falhou ao subir não conta.
  const vagas = computed(
    () =>
      MAX_ANEXOS_POR_CONVERSA -
      arquivos.filter(arquivo => arquivo.estado !== 'erro').length
  );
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
  // -> [{ id, pergunta }]
  const filaDepois = [];
  const esquecerFila = () => filaDepois.splice(0, filaDepois.length);

  // As mensagens escritas no meio do trabalho, do envio até a tela saber o que
  // houve com cada uma (`resolverDoMeio`).
  // -> [{ registroId, texto, vezes, conta, conversa, pedido, falhou }]
  const doMeio = [];

  // Quem desmonta o painel não quer mais a resposta.
  let desmontado = false;
  let requestSequence = 0;
  // Cada instância (o painel lateral e a conversa embutida numa tela) tem um
  // crachá; é com ele que ela segura e solta a pergunta pendente na store.
  const cracha = Symbol('guia');
  onBeforeUnmount(() => {
    desmontado = true;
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
  // trinta minutos uma resposta que não ia mostrar a ninguém. -> null quando parou.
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
    [...store.messages].reverse().find(m => m.message_type === 'user')?.message
      ?.content || null;

  const avisarFalha = ({ repetir, ...extra }) =>
    store.addAssistantMessage({
      content: t('AUTONOMIA_GUIDE.ERROR'),
      repetir,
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
    // #3158 (B8b) — a revisão de conversas que o turno começou também conta:
    // repetir começaria outra, paga.
    const revisao = data.revisao || null;
    const fez = fezAlgo(execucao) || Boolean(revisao);
    const repetir = fez ? null : pergunta || ultimaPergunta();
    const aviso = chave =>
      fez ? t('AUTONOMIA_GUIDE.DONE_NO_REPLY') : t(chave);
    if (data.status !== PRONTO) {
      avisarFalha({
        antesDosPedidos,
        content: aviso('AUTONOMIA_GUIDE.ERROR'),
        repetir,
        execucao,
        revisao,
      });
      contarOQueFez(execucao);
    } else if (data.available && data.text) {
      store.addAssistantMessage({
        antesDosPedidos,
        content: data.text,
        navigation: data.navigation || null,
        navigations: data.navigations || null,
        acao: data.acao || null,
        artigo: data.artigo || null,
        artigos: data.artigos || null,
        execucao,
        lembrancas: data.lembrancas || null,
        tarefa: data.tarefa || null,
        graficos: data.graficos || null,
        revisao,
        pedidoId,
      });
      contarOQueFez(execucao);
    } else if (data.retido) {
      // O Guia está no ar, mas não devolveu resposta. Dizer "indisponível" faria
      // a pessoa achar que o produto caiu; o texto pede para perguntar de novo,
      // sem oferecer suporte (#914). O que ele já fez neste turno aparece mesmo
      // assim (#855): mudou a conta.
      // A ação proposta e as telas escolhidas vêm junto: sem elas a pessoa
      // perguntava de novo e o Guia relia tudo.
      store.addAssistantMessage({
        antesDosPedidos,
        content: aviso('AUTONOMIA_GUIDE.WITHHELD'),
        navigation: data.navigation || null,
        navigations: data.navigations || null,
        acao: data.acao || null,
        artigos: data.artigos || null,
        execucao,
        tarefa: data.tarefa || null,
        // #3158 — o número veio da ferramenta, não do modelo: o gráfico fica.
        graficos: data.graficos || null,
        revisao,
        pedidoId,
        repetir,
      });
      contarOQueFez(execucao);
    } else {
      // Fora do ar fica escrito na conversa, como a falha: o aviso que sumia
      // sozinho deixava a pergunta sem resposta nenhuma para quem olhou depois.
      store.addAssistantMessage({
        antesDosPedidos,
        content: aviso('AUTONOMIA_GUIDE.UNAVAILABLE'),
        execucao,
        revisao,
        repetir,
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
      : filaDepois.shift();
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
    const proxima = filaDepois.shift();
    if (proxima) acompanharSozinho(proxima.id, conta, proxima.pergunta);
  };

  // O que voltou das mensagens do meio vai para a conversa em que cada uma foi
  // escrita. Se a pessoa está em outra, espera ela voltar. Se a conversa reabriu
  // sem a mensagem, ela volta para a tela junto.
  const resolverDoMeio = () => {
    if (desmontado) return;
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
        registroId = store.devolverPergunta(texto, pedido?.junto_de);
      }
      if (!pedido) {
        // O pedido anterior continua: a pessoa precisa saber que o "pare" não chegou.
        avisarFalha({
          content: t('AUTONOMIA_GUIDE.MID_WORK_NOT_SENT'),
          repetir: texto,
        });
      } else if (pedido.junto_de) {
        store.marcarJunto(registroId, pedido.id);
      } else {
        filaDepois.push({ id: pedido.id, pergunta: texto });
        if (!ocupado.value) seguirFila(conta);
      }
    });
  };

  // #861 — a conversa da tela pode não existir mais no servidor: apagada em
  // outra aba ou pelo próprio Guia. O 404 dela não pode
  // virar "não consegui" para sempre: a pergunta abre uma conversa nova, levando
  // o que está na tela como histórico. Sem conversa aberta, o 404 é o Guia fora
  // do ar para a conta, e não se repete.
  const abrirPedidoNoServidor = async (chave, payload) => {
    try {
      return await AutonomiaGuideAPI.chat(payload);
    } catch (error) {
      const conversaSumiu =
        error?.response?.status === 404 && Boolean(payload.conversaId);
      if (!conversaSumiu || !store.pendenteAtivo(chave)) throw error;
      store.definirConversa(null);
      return AutonomiaGuideAPI.chat({ ...payload, conversaId: null });
    }
  };

  // #934 — o que a pessoa vê na tela vai junto da pergunta. O × da etiqueta tira
  // só da próxima; na seguinte, a etiqueta volta.
  const telaAtual = computed(() => contextoAtual(route));
  const semTelaNaProxima = ref(false);
  const telaDaPergunta = () => {
    const tela = semTelaNaProxima.value ? undefined : telaAtual.value;
    semTelaNaProxima.value = false;
    return tela;
  };

  const requestReply = async (requestAccount, message, requestId, registro) => {
    const chave = store.abrirPendente(requestAccount, cracha);
    let pedido;
    try {
      ({ data: pedido } = await abrirPedidoNoServidor(chave, {
        message,
        history: store.toHistory(),
        routeContext: route.name,
        // #859 — o registro aberto (ex.: a automação 42); o servidor guarda só números.
        routeParams: route.params,
        tela: telaDaPergunta(),
        arquivos: store.arquivosProntos(),
        conversaId: store.conversaAtual(),
        anexos: anexosDe(registro),
      }));
    } catch {
      // A pergunta nem chegou ao servidor. A falha fica escrita na conversa, mesmo
      // que esta tela já tenha saído: a conversa é a mesma do painel lateral.
      if (store.pendenteAtivo(chave)) avisarFalha({ repetir: message });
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
    store.registrarPedidoPendente(chave, pedido.id, message);
    if (!aindaInteressa(requestAccount, requestId)) return;
    await acompanharResposta({
      id: pedido.id,
      chave,
      requestAccount,
      requestId,
    });
  };

  // #861 — a conversa reaberta tinha uma pergunta ainda sem resposta: o pedido
  // segue valendo no servidor (30 minutos), e a tela volta a buscar. Ela entra
  // na store como pendente (#859): se esta tela sair, o painel lateral adota.
  const retomarPendente = (pedidoId, conta) => {
    const chave = store.abrirPendente(conta, cracha);
    // A pergunta dela é a última da conversa agora; depois podem vir outras.
    store.registrarPedidoPendente(chave, pedidoId, ultimaPergunta());
    requestSequence += 1;
    isSending.value = true;
    acompanharResposta({
      id: pedidoId,
      chave,
      requestAccount: conta,
      requestId: requestSequence,
    });
  };

  const avisosDoTurno = () => ({
    fezSemResposta: t('AUTONOMIA_GUIDE.DONE_NO_REPLY'),
    retido: t('AUTONOMIA_GUIDE.WITHHELD'),
    falhou: t('AUTONOMIA_GUIDE.ERROR'),
    indisponivel: t('AUTONOMIA_GUIDE.UNAVAILABLE'),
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

  // "Nova conversa" só esquece a conversa na tela: a anterior continua guardada
  // e aparece no histórico.
  const resetConversation = () => {
    requestSequence += 1;
    isSending.value = false;
    transcrevendo.value = false;
    falhouAoAbrir.value = false;
    contaCarregada = accountId.value;
    esquecerFila();
    store.reset();
  };

  // Apagou a conversa que estava aberta: o painel começa outra.
  const conversaApagada = id => {
    if (id === store.conversaAtual()) resetConversation();
  };

  // #857 — sobe o arquivo e o deixa na conversa. O erro aparece no próprio
  // arquivo e num aviso com o motivo da plataforma (tipo ou tamanho).
  // #895 — foto ganha miniatura, mostrada no campo e depois no balão.
  const avisarLimiteDeAnexos = () =>
    useAlert(t('AUTONOMIA_GUIDE.FILE.LIMIT', { max: MAX_ANEXOS_POR_CONVERSA }));

  const anexarArquivo = async file => {
    if (vagas.value <= 0) {
      avisarLimiteDeAnexos();
      return;
    }
    const conta = accountId.value;
    const ehFoto = (file.type || '').startsWith('image/');
    const id = store.addArquivo(file.name, {
      tipo: ehFoto ? 'imagem' : 'documento',
      previa: ehFoto ? URL.createObjectURL(file) : null,
    });
    try {
      const { data } = await AutonomiaGuideAPI.enviarArquivo(file);
      if (accountId.value !== conta) return;
      store.marcarArquivo(id, 'pronto', data.signed_id);
    } catch (error) {
      if (accountId.value !== conta) return;
      store.marcarArquivo(id, 'erro');
      useAlert(
        motivoUtilizavel(error?.response?.data?.error) ||
          t('AUTONOMIA_GUIDE.FILE.FAILED')
      );
    }
  };

  // Abre a vez de uma pergunta: prende a conta e o número do pedido. Se a pessoa
  // trocar de conta antes da resposta, ela não cai na conversa da outra conta.
  const abrirPedido = () => {
    requestSequence += 1;
    aoPerguntar();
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

  // A pessoa escreveu enquanto o Guia ainda trabalhava. A mensagem entra no
  // trabalho em curso, e o Guia lê na próxima rodada e decide o que fazer com
  // ela — parar, mudar o caminho ou seguir. A resposta continua sendo a do
  // pedido em curso. Se ele terminou bem nessa hora, a mensagem vira pergunta
  // comum e a tela busca a resposta dela em seguida.
  // #4083 — a foto e o arquivo que esperavam no campo vão junto, e ele lê também.
  const juntarAoTrabalho = (message, texto) => {
    const pendente = store.pendente();
    if (!pendente?.id) {
      useAlert(t('AUTONOMIA_GUIDE.SENDING'));
      return false;
    }
    const conta = accountId.value;
    const registro = store.addUserMessage(message, { texto });
    const doEnvio = {
      registroId: registro.id,
      texto: message,
      vezes: store.vezesQueEscreveu(message),
      conta,
      conversa: store.conversaAtual(),
      pedido: null,
      falhou: false,
    };
    doMeio.push(doEnvio);
    AutonomiaGuideAPI.chat({
      message,
      routeContext: route.name,
      routeParams: route.params,
      tela: telaDaPergunta(),
      arquivos: store.arquivosProntos(),
      conversaId: store.conversaAtual(),
      anexos: anexosDe(registro),
      juntoDe: pendente.id,
    })
      .then(({ data }) => {
        doEnvio.pedido = data;
      })
      .catch(() => {
        doEnvio.falhou = true;
      })
      .finally(() => {
        // Com uma conversa abrindo, quem resolve é a abertura, no fim dela.
        if (!abrindoConversa.value) resolverDoMeio();
      });
    return true;
  };

  // GuideComposer clears the field only when this returns true. Accept = the question is in the
  // thread, so return right away and let the reply load behind the loader; false keeps the text.
  // #895 — só anexos, sem texto, também vale: o balão mostra os anexos e o Guia
  // recebe uma frase padrão (o servidor não responde a pergunta vazia).
  const sendMessage = message => {
    if (gravandoVoz.value) {
      useAlert(t('AUTONOMIA_GUIDE.VOICE.FINISH_FIRST'));
      return false;
    }
    const temTexto = Boolean(message?.trim());
    const prontos = pendentes.value.filter(item => item.estado === 'pronto');
    if (!temTexto && !prontos.length) return false;
    if (pendentes.value.some(item => item.estado === 'subindo')) {
      useAlert(t('AUTONOMIA_GUIDE.FILE.WAIT'));
      return false;
    }
    const conteudo = temTexto
      ? message
      : t('AUTONOMIA_GUIDE.FILE.DEFAULT_MESSAGE');
    const texto = temTexto ? message : '';
    if (ocupado.value && !transcrevendo.value) {
      return juntarAoTrabalho(conteudo, texto);
    }
    if (!podeEnviar()) return false;
    const { conta, pedido } = abrirPedido();
    const registro = store.addUserMessage(conteudo, { texto });
    requestReply(conta, conteudo, pedido, registro);
    return true;
  };

  // "Tentar de novo": volta a buscar a resposta do pedido que se perdeu no
  // caminho, ou manda a pergunta outra vez quando o Guia não fez nada.
  const tentarDeNovo = item => {
    if (item.retomar) {
      acompanharSozinho(
        item.retomar.id,
        accountId.value,
        item.retomar.pergunta
      );
      return;
    }
    sendMessage(item.repetir);
  };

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
    store.reset();
  };

  const saiuDaTela = () => desmontado;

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
    resetConversation,
    conversaApagada,
    recomecar,
    saiuDaTela,
    // envio
    sendMessage,
    tentarDeNovo,
    enviarVoz,
    tentarVozDeNovo,
    anexarArquivo,
    avisarLimiteDeAnexos,
  };
}
