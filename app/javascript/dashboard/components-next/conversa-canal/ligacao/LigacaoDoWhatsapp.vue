<script setup>
// Registro de ligação com a cara do WhatsApp (#1702): um balão com o
// ícone num círculo (telefone ou câmera), "Ligação de voz perdida" em vermelho quando
// ninguém atendeu ou foi recusada, e a hora embaixo. Quem escolhe é Message.vue, com a
// pele, para a mensagem de aviso que traz waha_call_summary, e decide o lado (#3571): a
// ligação feita pela empresa à direita, a recebida à esquerda. Retornar a ligação não
// existe pelo painel (a API não liga): o cartão só informa.
// A ligação encerrada da Cloud API (voice_call) usa o mesmo cartão; a feita pela
// empresa fica do lado dela, no verde, e a sem resposta não fica em vermelho (no app,
// vermelho é a perdida de quem recebe).
// #3530: a ligação atendida pela agente de IA traz o selo "Agente de IA" e, enquanto as falas chegam (voice_call.fala),
// o que está sendo dito. A que a agente ia atender e não pôde diz por quê (sem chave, sem crédito, chave recusada).
// O que depende do store e da conta (as falas, o caminho para quem administra) fica nos filhos FalasAoVivo e
// ResolverDaIa, montados só na ligação da agente: a ligação da Cloud e a comum não mudam.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMessageContext } from '../../message/provider.js';
import { MESSAGE_TYPES } from '../../message/constants';
import { useHoraDaPele } from '../useHoraDaPele';
import GravacaoDaLigacao from './GravacaoDaLigacao.vue';
import {
  duracaoPorExtenso,
  gravacaoDaLigacao,
  ligacaoPerdida,
  resumoDaLigacao,
  resumoDaLigacaoDaCloud,
} from './ligacao';
import FalasAoVivo from './FalasAoVivo.vue';
import ResolverDaIa from './ResolverDaIa.vue';

const { contentAttributes, createdAt, call, messageType, conversationId } =
  useMessageContext();
// #3508: com a gravação (ou o aviso dela), o cartão cresce e mostra o player e o resumo embaixo.
const comGravacao = computed(() => Boolean(gravacaoDaLigacao(call?.value)));
// Com o player à vista, a duração fica só nele (#3530: não repete "3 min 12 s" no cabeçalho).
const comPlayer = computed(() =>
  Boolean(gravacaoDaLigacao(call?.value)?.guardada)
);
const { t } = useI18n();

const resumo = computed(
  () =>
    resumoDaLigacao(contentAttributes.value) ||
    resumoDaLigacaoDaCloud(
      call?.value,
      messageType.value === MESSAGE_TYPES.OUTGOING
    )
);
const deSaida = computed(() => Boolean(resumo.value?.deSaida));
const perdida = computed(() => !deSaida.value && ligacaoPerdida(resumo.value));
const hora = useHoraDaPele(
  computed(() => resumo.value?.quando || createdAt.value)
);

// Chaves escritas por extenso: a trava de i18n confere cada uma.
const CHAVES = {
  missed: {
    voz: 'CONVERSA_CANAL.LIGACAO.VOZ_PERDIDA',
    video: 'CONVERSA_CANAL.LIGACAO.VIDEO_PERDIDA',
  },
  rejected: {
    voz: 'CONVERSA_CANAL.LIGACAO.VOZ_RECUSADA',
    video: 'CONVERSA_CANAL.LIGACAO.VIDEO_RECUSADA',
  },
  accepted: {
    voz: 'CONVERSA_CANAL.LIGACAO.VOZ_RECEBIDA',
    video: 'CONVERSA_CANAL.LIGACAO.VIDEO_RECEBIDA',
  },
};
// A feita pela empresa e atendida, sem o nome de quem ligou (Cloud API, #3571).
const CHAVES_DA_FEITA = {
  voz: 'CONVERSA_CANAL.LIGACAO.VOZ_FEITA',
  video: 'CONVERSA_CANAL.LIGACAO.VIDEO_FEITA',
};

// Atendida pelo painel (#3502): quem atendeu e quanto durou, ou que caiu.
const atendidaNoPainel = computed(
  () => resumo.value.resultado === 'accepted' && Boolean(resumo.value.agente)
);
const caiu = computed(() => atendidaNoPainel.value && resumo.value.caiu);
// #3512: passada para um colega; o cliente desligou enquanto ouvia a música; ou ninguém pôde atender a passagem e o
// painel encerrou (a conversa segue para escrever ao cliente).
const passada = computed(
  () => atendidaNoPainel.value && Boolean(resumo.value.passadaPor)
);
const desligouEsperando = computed(
  () => atendidaNoPainel.value && resumo.value.desligouNaEspera
);
const ninguemAtendeu = computed(
  () => atendidaNoPainel.value && resumo.value.semNinguem
);
const esperouPorExtenso = computed(() =>
  duracaoPorExtenso(resumo.value.esperou, t)
);

// Chaves escritas por extenso: a trava de i18n confere cada uma. No cartão o motivo
// abre a linha (maiúscula); na lista de ligações ele vem depois do "·" (MOTIVO_*).
const MOTIVOS = {
  ocupado: 'LIGACAO_NO_PAINEL.CONVERSA.DETALHE.OCUPADO',
  recusada: 'LIGACAO_NO_PAINEL.CONVERSA.DETALHE.RECUSADA',
  nao_atendeu: 'LIGACAO_NO_PAINEL.CONVERSA.DETALHE.NAO_ATENDEU',
  nao_chegou: 'LIGACAO_NO_PAINEL.CONVERSA.DETALHE.NAO_CHEGOU',
  cancelada: 'LIGACAO_NO_PAINEL.CONVERSA.DETALHE.CANCELADA',
  caiu: 'LIGACAO_NO_PAINEL.CONVERSA.DETALHE.CAIU',
};

// Chaves por extenso: a trava de i18n confere cada uma.
const MOTIVO_DA_IA = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_SEM_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_SEM_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_CHAVE_INVALIDA',
};
const motivoDaIa = computed(() => {
  const nao = resumo.value?.iaNaoAtendeu;
  return nao && MOTIVO_DA_IA[nao.motivo]
    ? t(MOTIVO_DA_IA[nao.motivo], { nome: nao.nome })
    : '';
});

// A agente atendeu e a ligação não acabou: FalasAoVivo mostra o que chega a esta aba.
const comAgenteEmCurso = computed(
  () =>
    resumo.value?.agenteIa &&
    resumo.value.resultado === 'accepted' &&
    !resumo.value.encerrada
);

// A gravação e as falas ao vivo pedem mais espaço; o motivo da IA com o caminho cabe em 320 px sem sair do balão.
const larguraDoBalao = computed(() => {
  if (comAgenteEmCurso.value || comGravacao.value) return 'w-[360px]';
  if (motivoDaIa.value && ligacaoPerdida(resumo.value)) return 'w-[320px]';
  return 'w-[260px]';
});

const detalhe = computed(() => {
  if (motivoDaIa.value && ligacaoPerdida(resumo.value)) return motivoDaIa.value;
  // Com o player, a duração já está nele (#3530).
  const duracao = comPlayer.value
    ? ''
    : duracaoPorExtenso(resumo.value.duracao, t);
  if (ninguemAtendeu.value) {
    return esperouPorExtenso.value
      ? t('LIGACAO_NO_PAINEL.CONVERSA.NINGUEM_ATENDEU_LINHA', {
          tempo: esperouPorExtenso.value,
        })
      : t('LIGACAO_NO_PAINEL.CONVERSA.NINGUEM_ATENDEU_ESCREVA');
  }
  if (desligouEsperando.value) {
    return esperouPorExtenso.value
      ? t('LIGACAO_NO_PAINEL.CONVERSA.DESLIGOU_EM_ESPERA_LINHA', {
          nome: resumo.value.agente,
          tempo: esperouPorExtenso.value,
        })
      : resumo.value.agente;
  }
  if (passada.value) {
    return duracao
      ? t('LIGACAO_NO_PAINEL.CONVERSA.PASSADA_LINHA', {
          quem: resumo.value.passadaPor,
          duracao,
        })
      : resumo.value.passadaPor;
  }
  // Ligação feita (#3509): o título diz quem ligou; aqui vai só o resultado, e nunca
  // fica vazio (#3571): tocando ainda é "Chamando…", para não parecer encerrada.
  if (deSaida.value && resumo.value.agente) {
    if (resumo.value.resultado === 'ringing')
      return t('LIGACAO_NO_PAINEL.CONVERSA.DETALHE.CHAMANDO');
    if (resumo.value.motivo) return t(MOTIVOS[resumo.value.motivo]);
    if (resumo.value.resultado === 'accepted' && !resumo.value.encerrada)
      return t('LIGACAO_NO_PAINEL.CONVERSA.DETALHE.EM_ANDAMENTO');
    if (caiu.value && duracao)
      return t('LIGACAO_NO_PAINEL.CONVERSA.CAIU_DEPOIS', { duracao });
    return duracao || t('LIGACAO_NO_PAINEL.CONVERSA.DETALHE.ENCERRADA');
  }
  if (caiu.value) {
    return duracao
      ? t('LIGACAO_NO_PAINEL.CONVERSA.NOME_E_DURACAO', {
          nome: resumo.value.agente,
          duracao,
        })
      : resumo.value.agente;
  }
  return atendidaNoPainel.value || resumo.value.noCelular ? duracao : '';
});

const titulo = computed(() => {
  const { resultado, video } = resumo.value;
  if (ninguemAtendeu.value)
    return t('LIGACAO_NO_PAINEL.CONVERSA.NINGUEM_ATENDEU');
  if (desligouEsperando.value)
    return t('LIGACAO_NO_PAINEL.CONVERSA.DESLIGOU_EM_ESPERA');
  if (deSaida.value && resumo.value.agente) {
    return t('LIGACAO_NO_PAINEL.CONVERSA.FEITA_POR', {
      nome: resumo.value.feitaPor,
    });
  }
  if (caiu.value) return t('LIGACAO_NO_PAINEL.CONVERSA.CAIU');
  if (comAgenteEmCurso.value) {
    return t('LIGACAO_NO_PAINEL.CONVERSA.AGENTE_NA_LIGACAO', {
      nome: resumo.value.agente,
    });
  }
  if (passada.value) {
    return t('LIGACAO_NO_PAINEL.CONVERSA.PASSADA_TITULO', {
      nome: resumo.value.agente,
    });
  }
  if (atendidaNoPainel.value) {
    return t('LIGACAO_NO_PAINEL.CONVERSA.ATENDIDA_POR', {
      nome: resumo.value.agente,
    });
  }
  if (resultado === 'accepted' && resumo.value.noCelular) {
    return t('LIGACAO_NO_PAINEL.CONVERSA.NO_CELULAR');
  }
  if (deSaida.value && resultado !== 'accepted') {
    return t('CONVERSA_CANAL.LIGACAO.VOZ_SEM_RESPOSTA');
  }
  // #3571: "feita" e "recebida" no título, e não só o lado e a seta, separam as duas.
  if (deSaida.value) return t(CHAVES_DA_FEITA[video ? 'video' : 'voz']);
  return t(CHAVES[resultado][video ? 'video' : 'voz']);
});

const icone = computed(() => {
  if (resumo.value.video) return 'i-ph-video-camera-fill';
  if (caiu.value) return 'i-ph-phone-disconnect-fill';
  if (desligouEsperando.value || ninguemAtendeu.value)
    return 'i-ph-phone-x-fill';
  if (deSaida.value) return 'i-ph-phone-outgoing-fill';
  return perdida.value ? 'i-ph-phone-x-fill' : 'i-ph-phone-incoming-fill';
});
</script>

<template>
  <div
    class="flex flex-col max-w-full py-2 ps-2 pe-3 rounded-[10px] shadow-[0_1px_0.5px_rgba(11,20,26,0.13)]"
    :class="[
      deSaida ? 'bg-[#D9FDD3] dark:bg-[#144D37]' : 'bg-white dark:bg-[#242626]',
      larguraDoBalao,
    ]"
    role="note"
    :aria-label="
      [
        titulo,
        resumo.agenteIa ? t('LIGACAO_NO_PAINEL.CONVERSA.SELO_IA') : '',
        detalhe,
        hora,
      ]
        .filter(Boolean)
        .join(', ')
    "
    data-ligacao-do-whatsapp
  >
    <div class="flex items-center gap-3">
      <span
        class="relative grid place-content-center size-10 shrink-0 rounded-full"
        :class="
          perdida
            ? 'bg-[#FDE7E9] dark:bg-[#3B1F24] text-[#EA0038] dark:text-[#F15C6D]'
            : 'bg-[#0A0A0A]/[0.06] dark:bg-white/10 text-[#3B3B3B] dark:text-[#FAFAFA]'
        "
        aria-hidden="true"
      >
        <span class="size-5" :class="icone" />
        <span
          v-if="comAgenteEmCurso"
          class="absolute -top-0.5 -end-0.5 size-3 rounded-full bg-[#25D366] ring-2 ring-white dark:ring-[#242626] motion-safe:animate-pulse"
        />
      </span>
      <span class="min-w-0" aria-hidden="true">
        <span
          class="block text-[14.2px] leading-[19px] font-medium"
          :class="
            perdida
              ? 'text-[#EA0038] dark:text-[#F15C6D]'
              : 'text-[#0A0A0A] dark:text-[#FAFAFA]'
          "
          data-titulo-da-ligacao
        >
          {{ titulo }}
        </span>
        <span
          v-if="resumo.agenteIa"
          class="inline-flex items-center gap-1 mt-0.5 px-1.5 py-0.5 rounded-md text-[12px] font-medium bg-[#25D366]/15 text-[#008069] dark:text-[#25D366]"
          data-selo-agente-ia
        >
          <span class="i-ph-sparkle-bold size-3.5" />
          {{ t('LIGACAO_NO_PAINEL.CONVERSA.SELO_IA') }}
        </span>
        <span
          v-if="detalhe"
          class="block text-[13px] text-[#3B3B3B] dark:text-[#D1D1D1]"
          data-detalhe-da-ligacao
        >
          {{ detalhe }}
        </span>
        <span
          v-if="hora"
          class="block text-[12px] text-[#666666] dark:text-[#A7A8A8]"
        >
          {{ hora }}
        </span>
      </span>
    </div>

    <p
      v-if="motivoDaIa && ligacaoPerdida(resumo)"
      class="m-0 mt-1 ps-[52px] text-[13px] text-[#3B3B3B] dark:text-[#D1D1D1]"
      data-cliente-sem-resposta
    >
      {{ t('LIGACAO_NO_PAINEL.CONVERSA.CLIENTE_SEM_RESPOSTA') }}
    </p>
    <ResolverDaIa
      v-if="motivoDaIa && ligacaoPerdida(resumo)"
      :motivo="resumo.iaNaoAtendeu.motivo"
      :nome="resumo.iaNaoAtendeu.nome"
      :call-id="call?.id || null"
      :avisado="call?.adminAvisado === true"
    />
    <FalasAoVivo
      v-if="comAgenteEmCurso"
      :call-id="resumo.callId"
      :agente="resumo.agente"
    />
    <div v-if="comGravacao" class="ps-1">
      <GravacaoDaLigacao
        :call="call"
        :conversation-id="conversationId"
        :hora="hora"
        :quem-atendeu="resumo.agente || ''"
      />
    </div>
  </div>
</template>
