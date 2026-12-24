<script setup>
// As ligações de voz das caixas WAHA no painel (#3502): um CartaoDaLigacao por ligação, o toque, o relógio e o
// áudio (audioDaLigacaoWaha). O cartão só desenha; aqui fica o que cada botão faz.
// Lugar: com a conversa da ligação aberta, o cartão entra na coluna dela, acima da caixa de escrever, e não cobre as
// mensagens (#3530, lugarDaLigacao.js): na largura da coluna, deitado enquanto toca, e sai depois que a agente de IA
// atende (o balão da ligação já mostra as falas ao vivo). Fora dela: no computador, à direita, acima da caixa de escrever; no celular,
// embaixo enquanto toca e no alto durante a ligação (a caixa de escrever fica livre).
// Espera e passar para colega (#3512): os botões só aparecem com o motor que sabe pôr em espera; a passagem segue os
// avisos voice_call.passagem (store) e o fechamento do áudio (4409 na troca, 4410 quando o lado extra acaba).
// Com a chave da caixa desligada, o servidor não manda o toque: a janela fica vazia e o painel segue igual a hoje.
// A ligação feita pelo atendente (#3509) usa o mesmo cartão; o fluxo dela fica em useLigarParaOCliente.
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  useTemplateRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useWindowSize } from '@vueuse/core';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useEmitter } from 'dashboard/composables/emitter';
import { useJanelaAberta } from 'dashboard/composables/useJanelaAberta';
import { ESCREVER_PARA_O_CLIENTE } from 'dashboard/components-next/conversa-canal/ligacao/ligacao';
import { ABRIR_MODELOS_DO_WHATSAPP } from 'dashboard/components-next/conversa-canal/pele';
import { sairDaSelecao } from 'dashboard/components-next/conversa-canal/encaminhar/selecaoParaEncaminhar';
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import { consultaEmLaco } from 'dashboard/helper/consultaEmLaco';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import {
  ERRO_DO_MICROFONE,
  abrirMicrofone,
  conectar,
  fecharAudio,
  motivoDoErroDoMicrofone,
  silenciar,
} from 'dashboard/composables/audioDaLigacaoWaha';
import {
  EM_CURSO,
  destinoDaReconexao,
  estadoAoAbrirOAudio,
  useLigacoesWahaStore,
} from 'dashboard/stores/ligacoesWaha';
import CartaoDaLigacao from './CartaoDaLigacao.vue';
import { useEscutaStore } from 'dashboard/stores/escuta';
import { lugarNaConversa, saiDaConversa } from './lugarDaLigacao';
import {
  AINDA_TOCANDO,
  CHAMANDO_O_CLIENTE,
  CLIENTE_NA_MUSICA,
  ESTADOS,
  RASCUNHO_DE_PERDIDA,
} from './estados';
import { rascunhoDaSaida, useLigarParaOCliente } from './useLigarParaOCliente';
import { rotaParaReconectar } from './saidaDaLigacao';

const props = defineProps({
  // O outro cartão de ligação está com o teclado aberto, e os dois não cabem.
  apertada: { type: Boolean, default: false },
  // Há outro cartão de ligação na tela.
  comOutra: { type: Boolean, default: false },
});

const TOQUE = '/audio/dashboard/ringtone.mp3';
// Por quanto tempo tenta voltar para a ligação (o motor encerra com 30 s sem o atendente).
const VOLTAR_EM_MS = 30000;
// O motor fechou o áudio porque a ligação terminou, ou porque ela foi aberta em outro lugar.
const FECHOU_NO_FIM = [1000, 4404];
const ABERTA_EM_OUTRO_LUGAR = 4409;
// No 4409, o motivo que o motor manda quando o lado extra (o colega) virou o principal: a passagem aconteceu (#3512).
const PASSADA_AO_COLEGA = 'handed_over';
// O lado extra (o colega que recebe a passagem) foi fechado: quem passou voltou ao cliente (#3512).
const LADO_ENCERRADO = 4410;
// O colega tem 30 s para atender; aos 2 min de música, o cartão lembra que o cliente espera; a linha "voltou" some em 10 s.
const PASSAR_EM_MS = 30000;
const ESPERA_LONGA_MS = 2 * 60 * 1000;
const AVISO_DE_VOLTA_MS = 10000;
// A lista de colegas aberta se atualiza sozinha.
const ATUALIZAR_COLEGAS_MS = 10000;
// Voltar para o cliente: 3 tentativas em 10 s.
const TENTATIVAS_DE_VOLTAR = 3;
const ENTRE_TENTATIVAS_MS = 3000;
// Quem recarregou no meio da ligação volta para ela (só nesta aba).
const MARCA_DA_LIGACAO = 'c2y:ligacao-waha';
// Os avisos de que outra pessoa ou o celular atendeu somem sozinhos.
const SOME_EM_MS = 8000;
const SOMEM_SOZINHOS = [
  ESTADOS.NO_CELULAR,
  ESTADOS.POR_COLEGA,
  ESTADOS.PASSAGEM_DESFEITA,
];
// O motor desiste do toque em 3 min. Se o aviso do fim não chegar, o cartão vira "Ligação perdida" sozinho.
const LIMITE_DO_TOQUE_MS = 3 * 60 * 1000;

const ligacoes = useLigacoesWahaStore();
const escuta = useEscutaStore();
const { algoNaFrente, gavetaAberta, noMeio } = useJanelaAberta();
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { width, height } = useWindowSize();

const celular = computed(() => width.value < 768);
const TELA_BAIXA = 496;
const JANELA_COM_FOLGA = 1440;

// Em ligação, o cartão grande esconderia o que a pessoa escreve na gaveta do celular, ou o X da janela no meio da tela
// (#4168): ele vira a barra fina sozinho e volta ao tamanho dele quando ela fechar. Quem toca em "Abrir" fica com ele
// aberto.
const abertaPelaPessoa = ref(null);
const encolhe = computed(
  () =>
    algoNaFrente.value &&
    (celular.value ||
      height.value <= TELA_BAIXA ||
      (noMeio.value && width.value < JANELA_COM_FOLGA))
);
watch([encolhe, () => props.apertada], () => {
  abertaPelaPessoa.value = null;
});
const contaId = computed(() => store.getters.getCurrentAccountId);

// O relógio dos cartões em ligação.
const agora = ref(Date.now());
let relogio = null;
// Também conta os toques até a agente de IA atender (#3530).
const precisaDoRelogio = computed(
  () =>
    Boolean(ligacoes.emCurso?.inicio) ||
    ligacoes.ligacoes.some(l => l.agenteAte && AINDA_TOCANDO.includes(l.estado))
);
watch(
  precisaDoRelogio,
  precisa => {
    clearInterval(relogio);
    relogio = null;
    if (!precisa) return;
    // O relógio pode ter ficado parado há horas: acerta já, para o primeiro segundo não contar toques do passado.
    agora.value = Date.now();
    relogio = setInterval(() => {
      agora.value = Date.now();
    }, 1000);
  },
  { immediate: true }
);

const doisDigitos = n => String(n).padStart(2, '0');
const formatar = segundos => {
  const total = Math.max(0, Math.round(segundos || 0));
  const horas = Math.floor(total / 3600);
  const minutos = Math.floor((total % 3600) / 60);
  const resto = total % 60;
  return horas
    ? `${horas}:${doisDigitos(minutos)}:${doisDigitos(resto)}`
    : `${doisDigitos(minutos)}:${doisDigitos(resto)}`;
};
const duracaoDe = ligacao => {
  if (ligacao.duracaoFinal != null) return formatar(ligacao.duracaoFinal);
  if (!ligacao.inicio) return '';
  return formatar((agora.value - ligacao.inicio) / 1000);
};

const tempoDeEspera = ligacao =>
  ligacao.emEsperaDesde
    ? formatar((agora.value - ligacao.emEsperaDesde) / 1000)
    : '';
const esperaLonga = ligacao =>
  Boolean(ligacao.emEsperaDesde) &&
  agora.value - ligacao.emEsperaDesde >= ESPERA_LONGA_MS;
const progressoPassagem = ligacao =>
  ligacao.passagemDesde
    ? Math.min(1, (agora.value - ligacao.passagemDesde) / PASSAR_EM_MS)
    : 0;
const ultimaMensagem = ligacao => {
  const mensagem = ligacao.ultimaMensagem;
  if (!mensagem) return '';
  return mensagem.arquivo
    ? t('LIGACAO_NO_PAINEL.CARTAO.ULTIMA_MENSAGEM_ARQUIVO', {
        nome: mensagem.arquivo,
      })
    : mensagem.texto || '';
};

const naConversa = ligacao =>
  String(route.params.conversation_id || '') ===
  String(ligacao.conversationDisplayId);

// O cartão vai para dentro da conversa aberta quando ela é a da ligação (Teleport; fora dela, flutua no canto). Com uma
// gaveta ou janela por cima da conversa, ele também flutua: lá dentro ficaria escondido (#4168). Com outra ligação na
// tela, idem: o cartão dela cobriria "Encerrar" ou "Atender" deste (#4086).
const conversaAVista = ligacao =>
  Boolean(lugarNaConversa.value) && naConversa(ligacao);
const vaiNaConversa = ligacao =>
  conversaAVista(ligacao) && !algoNaFrente.value && !props.comOutra;

// Mudar de lugar no documento tira o foco: quem ia apertar Enter em "Atender" continua nele.
const raiz = useTemplateRef('raiz');
watch(
  () => props.comOutra,
  async () => {
    const foco = document.activeElement;
    const noCartao = [raiz.value, lugarNaConversa.value].some(el =>
      el?.contains(foco)
    );
    if (!noCartao) return;
    await nextTick();
    if (document.activeElement === document.body)
      foco.focus({ preventScroll: true });
  }
);

const pequena = ligacao =>
  ligacao.pequeno ||
  ((encolhe.value || props.apertada) && abertaPelaPessoa.value !== ligacao.id);

const emOutraLigacaoCom = ligacao => {
  const emCurso = ligacoes.emCurso;
  if (!emCurso || emCurso.id === ligacao.id) return '';
  return ligacao.estado === ESTADOS.TOCANDO ? emCurso.contato.nome : '';
};

// O toque segue enquanto houver uma ligação tocando e ninguém em ligação aqui.
// Criado só no primeiro toque: sem ligação, a janela não carrega nada.
let toque = null;
const tocando = computed(
  () =>
    !ligacoes.emCurso &&
    ligacoes.ligacoes.some(l => l.estado === ESTADOS.TOCANDO)
);
watch(
  tocando,
  sim => {
    if (sim) {
      toque ||= Object.assign(new Audio(TOQUE), { loop: true });
      toque.play().catch(() => {});
      return;
    }
    if (!toque) return;
    toque.pause();
    toque.currentTime = 0;
  },
  { immediate: true }
);

// Saiu da ligação (encerrou, caiu, terminou): fecha o microfone e o áudio.
watch(
  () => ligacoes.emCurso?.id,
  (agoraEm, antes) => {
    if (antes && !agoraEm) {
      fecharAudio();
      sessionStorage.removeItem(MARCA_DA_LIGACAO);
    }
  }
);

const temporizadores = new Map();
// A lista de colegas aberta em cada cartão, atualizada a cada 10 s: a função que para a atualização (consultaEmLaco).
const listasAbertas = new Map();
const limitesDoToque = new Map();
const limitarOToque = ligacao => {
  // A ligação feita (#3509) tem o próprio limite (useLigarParaOCliente): o "não deu para ligar" não vira "não atendeu".
  if (ligacao.saida || !AINDA_TOCANDO.includes(ligacao.estado)) return;
  if (limitesDoToque.has(ligacao.id)) return;
  const falta = LIMITE_DO_TOQUE_MS - (Date.now() - ligacao.chegouEm);
  limitesDoToque.set(
    ligacao.id,
    setTimeout(
      () => {
        limitesDoToque.delete(ligacao.id);
        const ainda = ligacoes.ligacoes.find(l => l.id === ligacao.id);
        if (ainda && AINDA_TOCANDO.includes(ainda.estado))
          ligacoes.terminou({ id: ligacao.id, end_reason: 'ringing_timeout' });
      },
      Math.max(0, falta)
    )
  );
};
const avisosDeVolta = new Map();
const apagarOAvisoDeVolta = ligacao => {
  if (!ligacao.avisoDeVolta || avisosDeVolta.has(ligacao.id)) return;
  avisosDeVolta.set(
    ligacao.id,
    setTimeout(() => {
      avisosDeVolta.delete(ligacao.id);
      ligacoes.mudar(ligacao.id, { avisoDeVolta: '' });
    }, AVISO_DE_VOLTA_MS)
  );
};
watch(
  () =>
    ligacoes.ligacoes
      .map(l => `${l.id}:${l.estado}:${l.avisoDeVolta}`)
      .join(','),
  () => {
    // O cartão saiu com a lista de colegas aberta: a atualização dela para.
    listasAbertas.forEach((parar, id) => {
      if (ligacoes.ligacoes.some(l => l.id === id)) return;
      parar();
      listasAbertas.delete(id);
    });
    ligacoes.ligacoes.forEach(ligacao => {
      limitarOToque(ligacao);
      apagarOAvisoDeVolta(ligacao);
      if (!SOMEM_SOZINHOS.includes(ligacao.estado)) return;
      if (temporizadores.has(ligacao.id)) return;
      temporizadores.set(
        ligacao.id,
        setTimeout(() => {
          temporizadores.delete(ligacao.id);
          const ainda = ligacoes.ligacoes.find(l => l.id === ligacao.id);
          if (ainda && SOMEM_SOZINHOS.includes(ainda.estado))
            ligacoes.remover(ligacao.id);
        }, SOME_EM_MS)
      );
    });
  }
);

const mudar = (ligacao, mudancas) => ligacoes.mudar(ligacao.id, mudancas);
const tamanho = (ligacao, pequeno) => {
  abertaPelaPessoa.value = pequeno ? null : ligacao.id;
  mudar(ligacao, { pequeno });
};
const aindaEm = (ligacao, estado) =>
  ligacoes.ligacoes.find(l => l.id === ligacao.id)?.estado === estado;
// A resposta HTTP ainda vale: o aviso do motor não chegou antes e pôs o cartão onde ele deve estar (#3512).
const aindaAguardando = (ligacao, acao) =>
  ligacoes.ligacoes.find(l => l.id === ligacao.id)?.aguardando === acao;

const ESTADO_DO_ERRO_DO_MICROFONE = {
  [ERRO_DO_MICROFONE.BLOQUEADO]: ESTADOS.MICROFONE_BLOQUEADO,
  [ERRO_DO_MICROFONE.SEM_MICROFONE]: ESTADOS.SEM_MICROFONE,
  [ERRO_DO_MICROFONE.OCUPADO]: ESTADOS.MICROFONE_OCUPADO,
};

const estadoDoErroDaApi = (erro, ligacao) => {
  const corpo = erro?.response?.data || {};
  if (erro?.response?.status === 409 && corpo.error === 'already_accepted') {
    mudar(ligacao, { colega: corpo.accepted_by_agent_name || '' });
    return ESTADOS.POR_COLEGA;
  }
  if (erro?.response?.status === 409) return ESTADOS.JA_TERMINOU;
  // O motor não respondeu a tempo: não dá para saber se conectou. "Tentar de novo" pergunta ao motor de novo.
  if (corpo.error === 'unknown_state') return ESTADOS.INCERTO;
  return ESTADOS.NAO_DEU;
};

let ouvirAudio;

// Tenta voltar ao áudio por até 30 s, com uma senha nova a cada tentativa. Com o cliente na música, volta para lá.
// `voltaPara` guarda para onde o cartão volta; a espera, a volta ao cliente e a passagem desfeita que chegam no meio
// da reconexão o atualizam.
const reconectar = async ligacao => {
  const voltaPara = destinoDaReconexao(ligacao);
  const comeco = Date.now();
  mudar(ligacao, { estado: ESTADOS.RECONECTANDO, progresso: 0, voltaPara });
  const progresso = setInterval(() => {
    mudar(ligacao, {
      progresso: Math.min(1, (Date.now() - comeco) / VOLTAR_EM_MS),
    });
  }, 500);
  let espera = 1000;
  try {
    while (
      aindaEm(ligacao, ESTADOS.RECONECTANDO) &&
      Date.now() - comeco < VOLTAR_EM_MS
    ) {
      try {
        // eslint-disable-next-line no-await-in-loop
        const { data } = await LigacoesWahaAPI.enderecoDoAudio(ligacao.id);
        if (!aindaEm(ligacao, ESTADOS.RECONECTANDO)) return;
        const atual = ligacoes.ligacoes.find(l => l.id === ligacao.id);
        // eslint-disable-next-line no-await-in-loop
        await ouvirAudio(
          ligacao,
          data.audio_url,
          atual?.voltaPara || voltaPara,
          { reconexao: true }
        );
        return;
      } catch (erro) {
        // A ligação acabou enquanto voltava: o aviso do servidor diz como.
        if (
          erro?.response?.status === 409 ||
          FECHOU_NO_FIM.includes(erro?.code)
        ) {
          ligacoes.terminou({
            id: ligacao.id,
            end_reason: 'agent_disconnected',
          });
          return;
        }
      }
      const atraso = espera;
      // eslint-disable-next-line no-await-in-loop
      await new Promise(pronto => {
        setTimeout(pronto, atraso);
      });
      espera = Math.min(espera * 2, 5000);
    }
    if (aindaEm(ligacao, ESTADOS.RECONECTANDO))
      ligacoes.terminou({ id: ligacao.id, end_reason: 'agent_disconnected' });
  } finally {
    clearInterval(progresso);
  }
};

const marcar = ligacao =>
  sessionStorage.setItem(MARCA_DA_LIGACAO, String(ligacao.id));

// O áudio do colega que recebe a passagem fechou antes de ele ficar com a ligação: a passagem não aconteceu.
const fechouQuemRecebe = ligacao => {
  mudar(ligacao, {
    estado: ESTADOS.PASSAGEM_DESFEITA,
    motivoDesfeita: 'voltou',
  });
  LigacoesWahaAPI.passagem(ligacao.id, 'recusar').catch(() => {});
};

// O áudio fechou depois de aberto. Na ligação feita que ainda chama, o fim vem pelo status do motor; a conexão que
// caiu antes de o cliente atender cancela (o cliente atenderia para o silêncio).
const aoFecharOAudio = (ligacao, codigo, motivo) => {
  const atual = ligacao && ligacoes.ligacoes.find(l => l.id === ligacao.id);
  if (!atual || !EM_CURSO.includes(atual.estado)) return;
  if (atual.saida && CHAMANDO_O_CLIENTE.includes(atual.estado)) {
    if (FECHOU_NO_FIM.includes(codigo)) return;
    LigacoesWahaAPI.desligar(atual.id).catch(() => {});
    mudar(atual, { estado: ESTADOS.NAO_LIGOU });
    return;
  }
  if (atual.passadaPor) {
    fechouQuemRecebe(atual);
    return;
  }
  // A troca: o colega ficou com a ligação (o aviso do servidor confirma logo depois). O mesmo código com outro
  // motivo é o áudio aberto em outro lugar, não a passagem; sem motivo (um proxy pode tirá-lo), o aviso do
  // servidor ("passada" ou "desfeita") decide.
  if (
    codigo === ABERTA_EM_OUTRO_LUGAR &&
    CLIENTE_NA_MUSICA.includes(atual.estado)
  ) {
    if (motivo === PASSADA_AO_COLEGA) {
      mudar(atual, {
        estado: ESTADOS.POR_COLEGA,
        passada: true,
        emEsperaDesde: null,
      });
      return;
    }
    if (!motivo) return;
  }
  if (codigo === LADO_ENCERRADO) return;
  if (codigo === ABERTA_EM_OUTRO_LUGAR) {
    ligacoes.remover(ligacao.id);
    return;
  }
  if (FECHOU_NO_FIM.includes(codigo)) {
    // O aviso do servidor chega logo depois e pode trocar por "caiu" ou "sem som".
    ligacoes.mudar(ligacao.id, {
      estado: ESTADOS.ENCERRADA,
      fimProvisorio: true,
      duracaoFinal: atual.inicio
        ? Math.round((Date.now() - atual.inicio) / 1000)
        : null,
      pequeno: false,
    });
    return;
  }
  reconectar(ligacao);
};

ouvirAudio = async (
  ligacao,
  url,
  depois = ESTADOS.EM_LIGACAO,
  { reconexao = false } = {}
) => {
  await conectar(url, {
    aoTrocarMicrofone: () => mudar(ligacao, { foneTrocado: true }),
    aoFechar: (codigo, motivo) => aoFecharOAudio(ligacao, codigo, motivo),
  });
  const estado = estadoAoAbrirOAudio(
    ligacoes.ligacoes.find(l => l.id === ligacao.id),
    depois,
    reconexao
  );
  // O cartão saiu da reconexão enquanto o áudio abria: o áudio que abriu tarde não fica aberto à toa.
  if (!estado) {
    if (!ligacoes.emCurso) fecharAudio();
    return;
  }
  mudar(ligacao, {
    estado,
    inicio: ligacao.inicio || Date.now(),
    progresso: 0,
  });
  marcar(ligacao);
};

// O colega atende a passagem (#3512): o microfone abre, o áudio entra como lado extra e o servidor sabe que conectou.
// No direto a ligação já é dele; no falar antes, ele conversa com quem passou até a troca.
const receber = async ligacao => {
  mudar(ligacao, { estado: ESTADOS.ABRINDO_MICROFONE, foneTrocado: false });
  try {
    await abrirMicrofone();
  } catch (erro) {
    if (aindaEm(ligacao, ESTADOS.ABRINDO_MICROFONE))
      mudar(ligacao, {
        estado: ESTADO_DO_ERRO_DO_MICROFONE[motivoDoErroDoMicrofone(erro)],
      });
    return;
  }
  // Como no atender: o servidor encerra a outra ligação deste atendente; o cartão dela sai antes de o áudio abrir,
  // para o fechamento do áudio dela não virar uma reconexão.
  const outra = ligacoes.ligacoes.find(
    l => l.id !== ligacao.id && EM_CURSO.includes(l.estado)
  );
  let url;
  try {
    ({
      data: { audio_url: url },
    } = await LigacoesWahaAPI.passagem(ligacao.id, 'aceitar'));
  } catch (erro) {
    if (!aindaEm(ligacao, ESTADOS.ABRINDO_MICROFONE)) return;
    if (erro?.response?.status === 409)
      mudar(ligacao, {
        estado: ESTADOS.PASSAGEM_DESFEITA,
        motivoDesfeita: 'voltou',
      });
    else mudar(ligacao, { estado: ESTADOS.NAO_DEU });
    if (!ligacoes.emCurso) fecharAudio();
    return;
  }
  if (outra) ligacoes.remover(outra.id);
  const depois =
    ligacao.modoPassagem === 'falar_antes'
      ? ESTADOS.FALANDO_COM_COLEGA
      : ESTADOS.EM_LIGACAO;
  try {
    await ouvirAudio(ligacao, url, depois);
    LigacoesWahaAPI.passagem(ligacao.id, 'conectou').catch(() => {});
  } catch (_) {
    fechouQuemRecebe(ligacao);
  }
};

const atender = async ligacao => {
  if (ligacao.passadaPor) {
    receber(ligacao);
    return;
  }
  mudar(ligacao, { estado: ESTADOS.ABRINDO_MICROFONE, foneTrocado: false });
  // O microfone abre antes de atender no motor: sem ele, a ligação segue tocando no celular.
  try {
    await abrirMicrofone();
  } catch (erro) {
    if (aindaEm(ligacao, ESTADOS.ABRINDO_MICROFONE))
      mudar(ligacao, {
        estado: ESTADO_DO_ERRO_DO_MICROFONE[motivoDoErroDoMicrofone(erro)],
      });
    return;
  }
  if (!aindaEm(ligacao, ESTADOS.ABRINDO_MICROFONE)) {
    if (!ligacoes.emCurso) fecharAudio();
    return;
  }
  // Atender esta encerra a outra deste atendente, inclusive a que ele estava fazendo e ainda chama o cliente (o
  // servidor desliga no motor e no registro; aqui o cartão dela fecha). A feita que ainda não tinha registro vê o
  // cartão sumir e desliga sozinha (useLigarParaOCliente).
  const outra = ligacoes.ligacoes.find(
    l => l.id !== ligacao.id && EM_CURSO.includes(l.estado)
  );
  let url;
  try {
    ({
      data: { audio_url: url },
    } = await LigacoesWahaAPI.atender(ligacao.id));
  } catch (erro) {
    if (aindaEm(ligacao, ESTADOS.ABRINDO_MICROFONE))
      mudar(ligacao, { estado: estadoDoErroDaApi(erro, ligacao) });
    if (!ligacoes.emCurso) fecharAudio();
    return;
  }
  if (outra) ligacoes.remover(outra.id);
  try {
    await ouvirAudio(ligacao, url);
  } catch (_) {
    reconectar(ligacao);
  }
};

// A agente que ainda vale esperar. Passados 40 s da hora marcada sem ela atender (a ponte de voz fora, a OpenAI
// recusou), o cartão diz que ela não conseguiu e devolve a ligação à pessoa, em vez de dizer para sempre que ela está
// atendendo. Os 40 s cobrem o caminho inteiro no servidor: a fila do job, abrir a sessão na OpenAI e até 15 s de
// saudação (Waha::Ligacoes::Ia::Ponte::PRAZO_DA_SAUDACAO). Quando o servidor já sabe que ela não atende, a linha da
// conversa diz o motivo (ia_nao_atendeu).
const AGENTE_TOLERANCIA = 40000;
const agenteValendo = ligacao =>
  ligacao.agente &&
  ligacao.agenteAte &&
  agora.value - ligacao.agenteAte < AGENTE_TOLERANCIA
    ? ligacao.agente
    : '';
const agenteFalhou = ligacao =>
  ligacao.agente && !agenteValendo(ligacao) ? ligacao.agente : '';
// Quantos toques de 5 s faltam até a agente de IA atender (null = nenhuma agente vai atender).
const toquesDaAgente = ligacao => {
  if (!agenteValendo(ligacao)) return null;
  return Math.max(0, Math.ceil((ligacao.agenteAte - agora.value) / 5000));
};

// E1 (#3606): "Vou atender no celular" segura a agente 20 s (o servidor põe o teto de 60 s). A conta aparece no cartão
// só depois de segurar; antes, ele segue contando em toques.
const SEGURA_MS = 20000;
const segurarAgente = async ligacao => {
  emitter.emit(BUS_EVENTS.VAI_ATENDER_NO_CELULAR);
  const antes = ligacao.agenteAte;
  mudar(ligacao, {
    segurada: true,
    agenteAte: Math.max(antes || 0, Date.now() + SEGURA_MS),
  });
  try {
    const { data } = await LigacoesWahaAPI.segurarAgente(ligacao.id);
    mudar(ligacao, { agenteAte: data.agente_ate * 1000 });
  } catch (_) {
    mudar(ligacao, { segurada: false, agenteAte: antes });
  }
};
const segundosDaAgente = ligacao => {
  if (!ligacao.segurada || !agenteValendo(ligacao)) return null;
  return Math.max(0, Math.ceil((ligacao.agenteAte - agora.value) / 1000));
};
// C6 (#3606): a conversa já tem dona, e quem vê o cartão pode ser ela.
const souDona = ligacao =>
  Boolean(ligacao.donaId) && ligacao.donaId === store.getters.getCurrentUserID;

// "Passar para Bia": a agente atende já. Se não der, o cartão segue tocando e a pessoa ainda pode atender.
const deixarComAgente = ligacao => {
  mudar(ligacao, { agenteAte: Date.now() });
  LigacoesWahaAPI.deixarComAgente(ligacao.id).catch(() => {
    mudar(ligacao, { agenteAte: Date.now() - AGENTE_TOLERANCIA });
  });
};

const atenderNoCelular = ligacao => {
  emitter.emit(BUS_EVENTS.VAI_ATENDER_NO_CELULAR);
  ligacoes.remover(ligacao.id);
};

const recusar = ligacao => {
  ligacoes.remover(ligacao.id);
  LigacoesWahaAPI.recusar(ligacao.id).catch(() => {});
};

const encerrar = ligacao => {
  // Provisório: se o desligar não chegar ao motor, o aviso do servidor ("caiu") ainda corrige o cartão.
  mudar(ligacao, {
    estado: ESTADOS.ENCERRADA,
    fimProvisorio: true,
    duracaoFinal: ligacao.inicio
      ? Math.round((Date.now() - ligacao.inicio) / 1000)
      : null,
    pequeno: false,
  });
  LigacoesWahaAPI.desligar(ligacao.id).catch(() => {});
};

// Espera (#3512): o cartão só mostra "em espera" depois do sim do motor.
const esperar = async ligacao => {
  mudar(ligacao, {
    aguardando: 'espera',
    esperaFalhou: false,
    avisoDeVolta: '',
  });
  try {
    const { data } = await LigacoesWahaAPI.esperar(ligacao.id);
    if (!aindaAguardando(ligacao, 'espera')) return;
    const emEsperaDesde = data?.em_espera_desde
      ? data.em_espera_desde * 1000
      : Date.now();
    // O cliente já está na música, mesmo que o cartão tenha mudado no meio (reconectando volta para a espera).
    if (aindaEm(ligacao, ESTADOS.EM_LIGACAO))
      mudar(ligacao, {
        estado: ESTADOS.EM_ESPERA,
        aguardando: '',
        emEsperaDesde,
        esperaMudouEm: data?.espera_mudou_em ?? null,
      });
    else
      mudar(ligacao, {
        aguardando: '',
        emEsperaDesde,
        esperaMudouEm: data?.espera_mudou_em ?? null,
        voltaPara: ESTADOS.EM_ESPERA,
      });
  } catch (erro) {
    if (!aindaAguardando(ligacao, 'espera')) return;
    mudar(ligacao, {
      aguardando: '',
      esperaFalhou:
        erro?.response?.status !== 409 && aindaEm(ligacao, ESTADOS.EM_LIGACAO),
    });
  }
};

const pausa = ms =>
  new Promise(pronto => {
    setTimeout(pronto, ms);
  });

// Voltar para o cliente: só volta a "em ligação" com o sim do motor; tenta 3 vezes sozinho.
const voltarParaOCliente = async ligacao => {
  mudar(ligacao, { aguardando: 'retomar' });
  for (let tentativa = 0; tentativa < TENTATIVAS_DE_VOLTAR; tentativa += 1) {
    if (!aindaEm(ligacao, ESTADOS.EM_ESPERA)) {
      mudar(ligacao, { aguardando: '' });
      return;
    }
    try {
      // eslint-disable-next-line no-await-in-loop
      const { data } = await LigacoesWahaAPI.voltarParaOCliente(ligacao.id);
      if (!aindaAguardando(ligacao, 'retomar')) return;
      // O cliente voltou, mesmo que o cartão tenha mudado no meio (reconectando volta para a ligação).
      if (aindaEm(ligacao, ESTADOS.EM_ESPERA))
        mudar(ligacao, {
          estado: ESTADOS.EM_LIGACAO,
          aguardando: '',
          emEsperaDesde: null,
          esperaMudouEm: data?.espera_mudou_em ?? null,
        });
      else
        mudar(ligacao, {
          aguardando: '',
          emEsperaDesde: null,
          esperaMudouEm: data?.espera_mudou_em ?? null,
          voltaPara: ESTADOS.EM_LIGACAO,
        });
      return;
    } catch (erro) {
      // A ligação acabou, ou havia uma passagem e o cancelamento dela foi para um job (#3599): nos dois casos o aviso
      // do servidor leva o cartão.
      if (erro?.response?.status === 409) {
        mudar(ligacao, { aguardando: '' });
        return;
      }
    }
    // eslint-disable-next-line no-await-in-loop
    await pausa(ENTRE_TENTATIVAS_MS);
  }
  mudar(ligacao, { aguardando: '' });
};

const daLista = colega => ({ ...colega, situacao: 'livre' });
// Vale só a consulta mais recente de cada ligação: a que saiu antes de uma recusa não põe a lista velha por cima.
const consultasDeColegas = new Map();
const carregarColegas = async ligacao => {
  const vez = (consultasDeColegas.get(ligacao.id) || 0) + 1;
  consultasDeColegas.set(ligacao.id, vez);
  try {
    const { data } = await LigacoesWahaAPI.colegas(ligacao.id);
    if (consultasDeColegas.get(ligacao.id) !== vez) return;
    // Quem estava ocupado voltou a ficar livre: o aviso sai.
    if ((data.livres || []).some(({ id }) => id === ligacao.ocupadoId))
      mudar(ligacao, { ficouOcupado: '', ocupadoId: null });
    mudar(ligacao, {
      colegas: [
        ...(data.livres || []).map(daLista),
        ...(data.ocupados || []).map(colega => ({
          ...colega,
          situacao: colega.em_ligacao ? 'em_ligacao' : 'ocupado',
          sugerido: false,
        })),
      ],
    });
  } catch (_) {
    // A lista segue a última que chegou; a próxima atualização tenta de novo.
  }
};

// A lista aberta se atualiza sem atropelar a consulta anterior e para com a aba escondida (#3599).
const lista = (ligacao, aberta) => {
  listasAbertas.get(ligacao.id)?.();
  listasAbertas.delete(ligacao.id);
  if (!aberta) {
    mudar(ligacao, { ficouOcupado: '' });
    return;
  }
  listasAbertas.set(
    ligacao.id,
    consultaEmLaco(() => carregarColegas(ligacao), ATUALIZAR_COLEGAS_MS)
  );
};

// Toque no nome: o cliente vai para a música e o cartão toca para o colega.
const passar = async (ligacao, { id, modo }) => {
  const nome = ligacao.colegas.find(c => c.id === id)?.nome || '';
  mudar(ligacao, { ficouOcupado: '', esperaFalhou: false, avisoDeVolta: '' });
  try {
    await LigacoesWahaAPI.passar(ligacao.id, id, modo);
    mudar(ligacao, {
      estado: ESTADOS.PASSANDO,
      colega: nome,
      modoPassagem: modo,
      passagemDesde: Date.now(),
      emEsperaDesde: ligacao.emEsperaDesde || Date.now(),
    });
  } catch (erro) {
    if (erro?.response?.data?.error === 'colega_ocupado') {
      mudar(ligacao, {
        ficouOcupado: nome,
        ocupadoId: id,
        colegas: ligacao.colegas.map(c =>
          c.id === id ? { ...c, situacao: 'ocupado', sugerido: false } : c
        ),
      });
      carregarColegas(ligacao);
      return;
    }
    if (erro?.response?.status !== 409)
      mudar(ligacao, { esperaFalhou: aindaEm(ligacao, ESTADOS.EM_LIGACAO) });
  }
};

// Quem passou desiste: o aviso do servidor devolve o cartão para "em ligação".
const cancelarPassagem = ligacao => {
  LigacoesWahaAPI.passagem(ligacao.id, 'cancelar').catch(() => {});
};

const concluirPassagem = ligacao => {
  LigacoesWahaAPI.passagem(ligacao.id, 'concluir').catch(() => {});
};

// O colega: "Agora não". O cartão some e a ligação volta para quem passou.
const agoraNao = ligacao => {
  ligacoes.remover(ligacao.id);
  LigacoesWahaAPI.passagem(ligacao.id, 'recusar').catch(() => {});
};

const alternarMicrofone = ligacao => {
  const silenciado = !ligacao.silenciado;
  silenciar(silenciado);
  mudar(ligacao, { silenciado });
};

const irParaConversa = ligacao => {
  router.push(
    frontendURL(
      conversationUrl({
        accountId: contaId.value,
        id: ligacao.conversationDisplayId,
      })
    )
  );
};

const rascunho = ligacao => {
  if (ligacao.estado === ESTADOS.DESLIGOU_EM_ESPERA)
    return 'LIGACAO_NO_PAINEL.CARTAO.RASCUNHO_ESPERA';
  if (ligacao.saida)
    return `LIGACAO_NO_PAINEL.CARTAO.SAIDA.${rascunhoDaSaida(ligacao.estado)}`;
  return RASCUNHO_DE_PERDIDA.includes(ligacao.estado)
    ? 'LIGACAO_NO_PAINEL.CARTAO.RASCUNHO_PERDIDA'
    : 'LIGACAO_NO_PAINEL.CARTAO.RASCUNHO';
};

// "Escrever para o cliente": a mensagem pronta já na caixa de escrever da conversa. Nada é enviado.
// Na conversa aberta, o cartão só sai quando o texto entrou: com a resposta travada, ele fica para tentar de novo.
const escrever = ligacao => {
  const texto = t(rascunho(ligacao));
  if (naConversa(ligacao)) {
    emitter.emit(ESCREVER_PARA_O_CLIENTE, {
      texto,
      aceito: () => ligacoes.remover(ligacao.id),
    });
    return;
  }
  store.dispatch('draftMessages/set', {
    key: `draft-${ligacao.conversationDisplayId}-reply`,
    message: texto,
  });
  irParaConversa(ligacao);
  ligacoes.remover(ligacao.id);
};

// A ligação feita pelo atendente (#3509): as ações do cartão que são só dela.
const saida = useLigarParaOCliente({
  ligacoes,
  aoFecharOAudio,
  aoEntrarNaLigacao: marcar,
  // A mesma regra do botão do aviso das 24 horas (AvisoJanelaFechada): só com modelo para escolher.
  temModelo: inboxId =>
    (store.getters['inboxes/getWhatsAppTemplates'](inboxId) || []).length > 0,
});
const irPara = rota => router.push(rota);
const reconectarACaixa = ligacao =>
  irPara(
    rotaParaReconectar(ligacao.saida.caminho, {
      accountId: contaId.value,
      inboxId: ligacao.inboxId,
    })
  );
// Volta para a ligação em curso desta pessoa, com o áudio nesta aba (reconectando, com senha nova).
const voltarParaALigacao = async data => {
  ligacoes.retomar(data);
  const ligacao = ligacoes.ligacoes.find(l => l.id === data.id);
  await abrirMicrofone();
  reconectar(ligacao);
};

const ACOES_DA_SAIDA = {
  cancelar: saida.cancelar,
  ligarDeNovo: saida.ligarDeNovo,
  escrever,
  reconectarCaixa: reconectarACaixa,
  // Janela de 24 horas fechada na caixa com o Híbrido (#3748): o modelo sai pela oficial. Na conversa aberta, abre a
  // escolha de modelo (a mesma do aviso das 24 horas); fora dela, leva à conversa, onde o aviso tem o mesmo botão.
  escolherModelo: ligacao => {
    if (!naConversa(ligacao)) {
      irParaConversa(ligacao);
      return;
    }
    sairDaSelecao();
    emitter.emit(ABRIR_MODELOS_DO_WHATSAPP);
  },
  pedirAjuda: () => irPara({ name: 'central_de_ajuda' }),
  // Sem WhatsApp ou sem caixa: a ficha da pessoa, onde estão os outros canais e as anotações.
  anotarNoContato: ligacao =>
    irPara({
      name: 'relacionamentos_pessoa',
      params: {
        accountId: contaId.value,
        contactId: ligacao.contato.contatoId,
      },
    }),
  // Já em ligação em outra aba ou aparelho: a ligação passa para esta aba (como ao recarregar a página). Sem
  // microfone, o cartão diz como liberar e fica para tentar de novo.
  abrirAOutra: async ligacao => {
    try {
      await abrirMicrofone();
    } catch (erro) {
      mudar(ligacao, {
        estado: ESTADO_DO_ERRO_DO_MICROFONE[motivoDoErroDoMicrofone(erro)],
      });
      return;
    }
    ligacoes.remover(ligacao.id);
    voltarParaALigacao(ligacao.saida.outra);
  },
};
const FICA_NO_CARTAO = ['escrever', 'cancelar', 'ligarDeNovo', 'abrirAOutra'];
const naSaida = (ligacao, acao) => {
  if (!FICA_NO_CARTAO.includes(acao)) ligacoes.remover(ligacao.id);
  if (acao === 'fechar') return;
  ACOES_DA_SAIDA[acao](ligacao);
};

// Quem abre ou recarrega a página com uma ligação já tocando para ele (#3530): o cartão aparece, com a agente de IA e
// os toques que faltam, como para quem já estava na tela.
const buscarOQueToca = async () => {
  if (!store.getters.getCurrentUserReceivesCalls) return;
  // Só nas contas com as ligações no painel: nas outras, nenhuma busca a mais ao abrir a página.
  const comLigacoes = store.getters['accounts/isFeatureEnabledonAccount'](
    contaId.value,
    'ligacoes_no_painel'
  );
  if (!comLigacoes) return;
  try {
    const { data, status } = await LigacoesWahaAPI.ativa({ tocando: true });
    if (status !== 204 && data?.id) ligacoes.tocou(data);
  } catch (_) {
    // Sem a busca, a ligação segue tocando no celular e para quem já estava na tela.
  }
};

// #3890: a internet caiu e voltou no meio da ligação. O aviso de quem
// começou ou parou de ouvir pode ter se perdido: relê a lista no servidor.
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED, async () => {
  const id = ligacoes.emCurso?.id;
  if (!id) return;
  try {
    const { data } = await LigacoesWahaAPI.ativa();
    if (data?.id === id) ligacoes.ouvintes({ id, ouvintes: data.ouvintes });
  } catch (_) {
    // Sem a releitura, a lista se acerta no próximo aviso de quem ouve.
  }
});

// A página recarregou no meio da ligação: volta para ela.
onMounted(async () => {
  if (!sessionStorage.getItem(MARCA_DA_LIGACAO)) {
    buscarOQueToca();
    return;
  }
  try {
    const { data, status } = await LigacoesWahaAPI.ativa();
    if (status === 204 || !data?.id) {
      // A ligação de antes já acabou: pode haver outra tocando agora.
      sessionStorage.removeItem(MARCA_DA_LIGACAO);
      buscarOQueToca();
      return;
    }
    await voltarParaALigacao(data);
  } catch (_) {
    sessionStorage.removeItem(MARCA_DA_LIGACAO);
    buscarOQueToca();
  }
});

onBeforeUnmount(() => {
  clearInterval(relogio);
  temporizadores.forEach(clearTimeout);
  limitesDoToque.forEach(clearTimeout);
  avisosDeVolta.forEach(clearTimeout);
  listasAbertas.forEach(parar => parar());
  toque?.pause();
});

// Com o celular deitado, os dois cartões não cabem um sobre o outro: ficam lado a lado.
const AO_LADO_DO_OUTRO =
  '[@media(max-height:31rem)]:group-data-[duas]/ligacao:![--outra-ligacao:0px] [@media(max-height:31rem)]:group-data-[duas]/ligacao:!w-[calc(50%-1.375rem-var(--guia-ao-lado,0px)/2)] [@media(max-height:31rem)]:group-data-[duas]/ligacao:ltr:!left-4 [@media(max-height:31rem)]:group-data-[duas]/ligacao:ltr:!right-auto [@media(max-height:31rem)]:group-data-[duas]/ligacao:rtl:!right-4 [@media(max-height:31rem)]:group-data-[duas]/ligacao:rtl:!left-auto';
const NO_PE_DA_TELA_BAIXA = '[@media(max-height:31rem)]:!bottom-2';
// Abaixo do outro cartão de ligação, se houver, e dos botões da janela que os tem no alto (`--topo-da-ligacao`).
const NO_ALTO =
  'top-[min(var(--topo-da-ligacao,0.75rem)+var(--outra-ligacao,0px),max(0.75rem,var(--outra-ligacao,0px)-2rem,100dvh-var(--cartao-waha,0px)-0.5rem))]';
// Do pé da tela até ele (`--pe`), sem deixar o alto dele sair (#4086).
const NO_PE =
  'bottom-[max(var(--piso,0.5rem),min(var(--pe),100dvh-var(--cartao-waha,0px)-0.75rem))]';
const DEITADO_COM_OUTRA =
  '[@media(max-height:31rem)]:group-data-[duas]/ligacao:!bottom-2 [@media(max-height:31rem)]:group-data-[duas]/ligacao:!top-auto';
const lugar = computed(() => {
  const { emCurso } = ligacoes;
  // Tocando em tela baixa, o cartão precisa da altura toda; se nem assim cabe, os botões ficam e o alto dele sai.
  const noAlto = [
    NO_ALTO,
    !emCurso &&
      '[@media(min-height:24.01rem)_and_(max-height:31rem)]:!top-3 [@media(max-height:24rem)]:!top-auto [@media(max-height:24rem)]:!bottom-2',
  ];
  if (!celular.value)
    return [
      'ltr:right-[calc(1rem+var(--guia-ao-lado,0px))] rtl:right-4 w-[400px] max-w-[calc(100vw-2rem-var(--guia-ao-lado,0px))]',
      // A janela fica no meio da tela, com os botões embaixo: no alto, o cartão não os tapa (#4168).
      ...(noMeio.value
        ? noAlto
        : [
            gavetaAberta.value
              ? '[--pe:max(9rem,6rem+var(--guia-embaixo,0px)+var(--outra-ligacao,0px))]'
              : '[--pe:max(9rem,1rem+var(--guia-embaixo,0px)+var(--outra-ligacao,0px))]',
            NO_PE,
            DEITADO_COM_OUTRA,
            !emCurso && NO_PE_DA_TELA_BAIXA,
          ]),
    ];
  // Com uma gaveta aberta, o que ela pergunta fica no alto e os botões no rodapé: o cartão fica entre os dois (#4168).
  if (noMeio.value) return ['inset-x-4', ...noAlto];
  if (gavetaAberta.value)
    return [
      'inset-x-4 [--pe:calc(7.5rem+var(--guia-embaixo,0px)+var(--outra-ligacao,0px))]',
      NO_PE,
      DEITADO_COM_OUTRA,
      !emCurso && NO_PE_DA_TELA_BAIXA,
    ];
  // Com o cliente em espera ele é alto: sobe o que falta para não tapar os botões do outro.
  if (emCurso && !props.apertada)
    return [
      'inset-x-4 top-[min(6rem,max(0.75rem,100dvh-var(--as-duas,0px)-var(--guia-embaixo,0px)-4px))] [@media(max-height:31rem)]:top-2',
      DEITADO_COM_OUTRA,
    ];
  return [
    'inset-x-4 [--pe:max(0.75rem,7px+var(--guia-embaixo,0px))] group-data-[duas]/ligacao:[--pe:calc(1rem+var(--guia-embaixo,0px)+var(--outra-ligacao,0px))]',
    NO_PE,
    DEITADO_COM_OUTRA,
    !emCurso && NO_PE_DA_TELA_BAIXA,
  ];
});
</script>

<template>
  <div
    v-show="ligacoes.ligacoes.length"
    ref="raiz"
    class="fixed z-50 flex flex-col gap-3"
    :class="[lugar, AO_LADO_DO_OUTRO]"
  >
    <Teleport
      v-for="ligacao in ligacoes.ligacoes"
      :key="ligacao.id"
      :to="lugarNaConversa || 'body'"
      :disabled="!vaiNaConversa(ligacao)"
    >
      <!-- Na conversa: na largura da coluna, deitado; some depois que a agente de IA atende (o balão diz). -->
      <div
        v-if="!(conversaAVista(ligacao) && saiDaConversa(ligacao))"
        :class="vaiNaConversa(ligacao) && 'w-full px-4 pt-1 pb-2'"
      >
        <CartaoDaLigacao
          :estado="ligacao.estado"
          :contato="ligacao.contato"
          :caixa="ligacao.caixa"
          :duracao="duracaoDe(ligacao)"
          :silenciado="ligacao.silenciado"
          :colega="ligacao.colega"
          :conversa-id="ligacao.conversationDisplayId"
          :progresso-reconexao="ligacao.progresso"
          :pequeno="pequena(ligacao)"
          :em-outra-ligacao-com="emOutraLigacaoCom(ligacao)"
          :fone-trocado="ligacao.foneTrocado"
          :na-conversa="naConversa(ligacao)"
          :algo-aberto="algoNaFrente"
          :espera="ligacao.espera"
          :tempo-de-espera="tempoDeEspera(ligacao)"
          :espera-longa="esperaLonga(ligacao)"
          :colegas="ligacao.colegas"
          :modo-passagem="ligacao.modoPassagem"
          :progresso-passagem="progressoPassagem(ligacao)"
          :aviso-de-volta="ligacao.avisoDeVolta"
          :passada-por="ligacao.passadaPor"
          :ultima-mensagem="ultimaMensagem(ligacao)"
          :motivo-desfeita="ligacao.motivoDesfeita"
          :passada="ligacao.passada"
          :pode-passar="ligacao.podePassar"
          :aguardando="ligacao.aguardando"
          :espera-falhou="ligacao.esperaFalhou"
          :ficou-ocupado="ligacao.ficouOcupado"
          :agente="agenteValendo(ligacao)"
          :agente-falhou="agenteFalhou(ligacao)"
          :toques-da-agente="toquesDaAgente(ligacao)"
          :segundos-da-agente="segundosDaAgente(ligacao)"
          :dona="ligacao.dona"
          :sou-dona="souDona(ligacao)"
          :agente-ia="ligacao.agenteIa"
          :saida="ligacao.saida || null"
          :ouvintes="(ligacao.ouvintes || []).map(o => o.nome)"
          :escutando="Boolean(escuta.ouvindoId)"
          @atender="atender(ligacao)"
          @tentar-de-novo="atender(ligacao)"
          @recusar="recusar(ligacao)"
          @deixar-com-agente="deixarComAgente(ligacao)"
          @atender-no-celular="atenderNoCelular(ligacao)"
          @vou-atender-no-celular="segurarAgente(ligacao)"
          @encerrar="encerrar(ligacao)"
          @alternar-microfone="alternarMicrofone(ligacao)"
          @fechar="ligacoes.remover(ligacao.id)"
          @escrever="escrever(ligacao)"
          @ir-para-conversa="irParaConversa(ligacao)"
          @diminuir="tamanho(ligacao, true)"
          @aumentar="tamanho(ligacao, false)"
          @espera="esperar(ligacao)"
          @retomar="voltarParaOCliente(ligacao)"
          @lista="aberta => lista(ligacao, aberta)"
          @passar="escolha => passar(ligacao, escolha)"
          @cancelar-passagem="cancelarPassagem(ligacao)"
          @concluir-passagem="concluirPassagem(ligacao)"
          @agora-nao="agoraNao(ligacao)"
          @saida="acao => naSaida(ligacao, acao)"
        />
      </div>
    </Teleport>
  </div>
</template>
