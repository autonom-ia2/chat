<script setup>
// As ligações de voz das caixas WAHA no painel (#3502): um CartaoDaLigacao por ligação, o toque, o relógio e o
// áudio (audioDaLigacaoWaha). O cartão só desenha; aqui fica o que cada botão faz.
// Lugar: com a conversa da ligação aberta, o cartão entra na coluna dela, acima da caixa de escrever, e não cobre as
// mensagens (#3530, lugarDaLigacao.js): na largura da coluna, deitado enquanto toca, e sai depois que a agente de IA
// atende (o balão da ligação já mostra as falas ao vivo). Fora dela: no computador, à direita, acima da caixa de escrever; no celular,
// embaixo enquanto toca e no alto durante a ligação (a caixa de escrever fica livre).
// Com a chave da caixa desligada, o servidor não manda o toque: a janela fica vazia e o painel segue igual a hoje.
// A ligação feita pelo atendente (#3509) usa o mesmo cartão; o fluxo dela fica em useLigarParaOCliente.
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useWindowSize } from '@vueuse/core';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import {
  ERRO_DO_MICROFONE,
  abrirMicrofone,
  conectar,
  fecharAudio,
  motivoDoErroDoMicrofone,
  silenciar,
} from 'dashboard/composables/audioDaLigacaoWaha';
import { EM_CURSO, useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import CartaoDaLigacao from './CartaoDaLigacao.vue';
import { lugarNaConversa, saiDaConversa } from './lugarDaLigacao';
import {
  AINDA_TOCANDO,
  CHAMANDO_O_CLIENTE,
  ESTADOS,
  RASCUNHO_DE_PERDIDA,
} from './estados';
import { rascunhoDaSaida, useLigarParaOCliente } from './useLigarParaOCliente';

const TOQUE = '/audio/dashboard/ringtone.mp3';
// Por quanto tempo tenta voltar para a ligação (o motor encerra com 30 s sem o atendente).
const VOLTAR_EM_MS = 30000;
// O motor fechou o áudio porque a ligação terminou, ou porque ela foi aberta em outro lugar.
const FECHOU_NO_FIM = [1000, 4404];
const ABERTA_EM_OUTRO_LUGAR = 4409;
// Quem recarregou no meio da ligação volta para ela (só nesta aba).
const MARCA_DA_LIGACAO = 'c2y:ligacao-waha';
// Os avisos de que outra pessoa ou o celular atendeu somem sozinhos.
const SOME_EM_MS = 8000;
const SOMEM_SOZINHOS = [ESTADOS.NO_CELULAR, ESTADOS.POR_COLEGA];
// O motor desiste do toque em 3 min. Se o aviso do fim não chegar, o cartão vira "Ligação perdida" sozinho.
const LIMITE_DO_TOQUE_MS = 3 * 60 * 1000;

const ligacoes = useLigacoesWahaStore();
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { width } = useWindowSize();

const celular = computed(() => width.value < 768);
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

const naConversa = ligacao =>
  String(route.params.conversation_id || '') ===
  String(ligacao.conversationDisplayId);

// O cartão vai para dentro da conversa aberta quando ela é a da ligação (Teleport; fora dela, flutua no canto).
const vaiNaConversa = ligacao =>
  Boolean(lugarNaConversa.value) && naConversa(ligacao);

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
watch(
  () => ligacoes.ligacoes.map(l => `${l.id}:${l.estado}`).join(','),
  () => {
    ligacoes.ligacoes.forEach(ligacao => {
      limitarOToque(ligacao);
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
const aindaEm = (ligacao, estado) =>
  ligacoes.ligacoes.find(l => l.id === ligacao.id)?.estado === estado;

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

// Tenta voltar ao áudio por até 30 s, com uma senha nova a cada tentativa.
const reconectar = async ligacao => {
  const comeco = Date.now();
  mudar(ligacao, { estado: ESTADOS.RECONECTANDO, progresso: 0 });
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
        // eslint-disable-next-line no-await-in-loop
        await ouvirAudio(ligacao, data.audio_url);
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

// O áudio fechou depois de aberto. Na ligação feita que ainda chama, o fim vem pelo status do motor; a conexão que
// caiu antes de o cliente atender cancela (o cliente atenderia para o silêncio).
const aoFecharOAudio = (ligacao, codigo) => {
  const atual = ligacao && ligacoes.ligacoes.find(l => l.id === ligacao.id);
  if (!atual || !EM_CURSO.includes(atual.estado)) return;
  if (atual.saida && CHAMANDO_O_CLIENTE.includes(atual.estado)) {
    if (FECHOU_NO_FIM.includes(codigo)) return;
    LigacoesWahaAPI.desligar(atual.id).catch(() => {});
    mudar(atual, { estado: ESTADOS.NAO_LIGOU });
    return;
  }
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

ouvirAudio = async (ligacao, url) => {
  await conectar(url, {
    aoTrocarMicrofone: () => mudar(ligacao, { foneTrocado: true }),
    aoFechar: codigo => aoFecharOAudio(ligacao, codigo),
  });
  mudar(ligacao, {
    estado: ESTADOS.EM_LIGACAO,
    inicio: ligacao.inicio || Date.now(),
    progresso: 0,
  });
  marcar(ligacao);
};

const atender = async ligacao => {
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

// "Passar para Bia": a agente atende já. Se não der, o cartão segue tocando e a pessoa ainda pode atender.
const deixarComAgente = ligacao => {
  mudar(ligacao, { agenteAte: Date.now() });
  LigacoesWahaAPI.deixarComAgente(ligacao.id).catch(() => {
    mudar(ligacao, { agenteAte: Date.now() - AGENTE_TOLERANCIA });
  });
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
  if (ligacao.saida)
    return `LIGACAO_NO_PAINEL.CARTAO.SAIDA.${rascunhoDaSaida(ligacao.estado)}`;
  return RASCUNHO_DE_PERDIDA.includes(ligacao.estado)
    ? 'LIGACAO_NO_PAINEL.CARTAO.RASCUNHO_PERDIDA'
    : 'LIGACAO_NO_PAINEL.CARTAO.RASCUNHO';
};

// "Escrever para o cliente": a mensagem pronta já na caixa de escrever da conversa. Nada é enviado.
const escrever = ligacao => {
  const texto = t(rascunho(ligacao));
  if (naConversa(ligacao)) {
    emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, texto);
  } else {
    store.dispatch('draftMessages/set', {
      key: `draft-${ligacao.conversationDisplayId}-reply`,
      message: texto,
    });
    irParaConversa(ligacao);
  }
  ligacoes.remover(ligacao.id);
};

// A ligação feita pelo atendente (#3509): as ações do cartão que são só dela.
const saida = useLigarParaOCliente({
  ligacoes,
  aoFecharOAudio,
  aoEntrarNaLigacao: marcar,
});
const irPara = rota => router.push(rota);
const reconectarACaixa = ligacao => {
  const params = { accountId: contaId.value, inboxId: ligacao.inboxId };
  irPara(
    ligacao.saida.caminho === 'gestor'
      ? {
          name: 'settings_inbox_show',
          params: { ...params, tab: 'connection' },
        }
      : { name: 'autonomia_invite_connection', params }
  );
};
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

// A página recarregou no meio da ligação: volta para ela.
onMounted(async () => {
  if (!sessionStorage.getItem(MARCA_DA_LIGACAO)) return;
  try {
    const { data, status } = await LigacoesWahaAPI.ativa();
    if (status === 204 || !data?.id) {
      sessionStorage.removeItem(MARCA_DA_LIGACAO);
      return;
    }
    await voltarParaALigacao(data);
  } catch (_) {
    sessionStorage.removeItem(MARCA_DA_LIGACAO);
  }
});

onBeforeUnmount(() => {
  clearInterval(relogio);
  temporizadores.forEach(clearTimeout);
  limitesDoToque.forEach(clearTimeout);
  toque?.pause();
});

const lugar = computed(() => {
  if (!celular.value) return 'right-4 bottom-36 w-[400px]';
  return ligacoes.emCurso ? 'inset-x-3 top-24' : 'inset-x-3 bottom-3';
});
</script>

<template>
  <div
    v-show="ligacoes.ligacoes.length"
    class="fixed z-50 flex flex-col gap-3"
    :class="lugar"
  >
    <Teleport
      v-for="ligacao in ligacoes.ligacoes"
      :key="ligacao.id"
      :to="lugarNaConversa || 'body'"
      :disabled="!vaiNaConversa(ligacao)"
    >
      <!-- Na conversa: na largura da coluna, deitado; some depois que a agente de IA atende (o balão diz). -->
      <div
        v-if="!(vaiNaConversa(ligacao) && saiDaConversa(ligacao))"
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
          :pequeno="ligacao.pequeno"
          :em-outra-ligacao-com="emOutraLigacaoCom(ligacao)"
          :fone-trocado="ligacao.foneTrocado"
          :na-conversa="naConversa(ligacao)"
          :agente="agenteValendo(ligacao)"
          :agente-falhou="agenteFalhou(ligacao)"
          :toques-da-agente="toquesDaAgente(ligacao)"
          :agente-ia="ligacao.agenteIa"
          :saida="ligacao.saida || null"
          @atender="atender(ligacao)"
          @tentar-de-novo="atender(ligacao)"
          @recusar="recusar(ligacao)"
          @deixar-com-agente="deixarComAgente(ligacao)"
          @atender-no-celular="ligacoes.remover(ligacao.id)"
          @encerrar="encerrar(ligacao)"
          @alternar-microfone="alternarMicrofone(ligacao)"
          @fechar="ligacoes.remover(ligacao.id)"
          @escrever="escrever(ligacao)"
          @ir-para-conversa="irParaConversa(ligacao)"
          @diminuir="mudar(ligacao, { pequeno: true })"
          @aumentar="mudar(ligacao, { pequeno: false })"
          @saida="acao => naSaida(ligacao, acao)"
        />
      </div>
    </Teleport>
  </div>
</template>
