<script setup>
// Registro de ligação com a cara do WhatsApp (#1702): um balão do lado do cliente com o
// ícone num círculo (telefone ou câmera), "Ligação de voz perdida" em vermelho quando
// ninguém atendeu ou foi recusada, e a hora embaixo. Quem escolhe é Message.vue, com a
// pele, para a mensagem de aviso que traz waha_call_summary. Retornar a ligação não
// existe pelo painel (a API não liga): o cartão só informa.
// A ligação encerrada da Cloud API (voice_call) usa o mesmo cartão; a feita pela
// empresa fica do lado dela, no verde, e a sem resposta não fica em vermelho (no app,
// vermelho é a perdida de quem recebe).
// #3530: a ligação atendida pela agente de IA traz o selo "Agente de IA" e, enquanto as falas chegam (voice_call.fala),
// o que está sendo dito. A que a agente ia atender e não pôde diz por quê (sem chave, sem crédito, chave recusada).
import { computed } from 'vue';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { usePermissoesDaJornada } from 'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada';
import { useCaminhosDasLigacoes } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useLigacoesDoAgente';
import { useI18n } from 'vue-i18n';
import { useMessageContext } from '../../message/provider.js';
import { MESSAGE_TYPES } from '../../message/constants';
import { useHoraDaPele } from '../useHoraDaPele';
import {
  duracaoPorExtenso,
  ligacaoPerdida,
  resumoDaLigacao,
  resumoDaLigacaoDaCloud,
} from './ligacao';

const { contentAttributes, createdAt, call, messageType } = useMessageContext();
const { t } = useI18n();
const ligacoesWaha = useLigacoesWahaStore();
const { podeColocarChave } = usePermissoesDaJornada();
const { colocarChave } = useCaminhosDasLigacoes();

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
    voz: 'CONVERSA_CANAL.LIGACAO.VOZ',
    video: 'CONVERSA_CANAL.LIGACAO.VIDEO',
  },
};

// Atendida pelo painel (#3502): quem atendeu e quanto durou, ou que caiu.
const atendidaNoPainel = computed(
  () => resumo.value.resultado === 'accepted' && Boolean(resumo.value.agente)
);
const caiu = computed(() => atendidaNoPainel.value && resumo.value.caiu);

// Chaves por extenso: a trava de i18n confere cada uma.
const MOTIVO_DA_IA = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_SEM_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_SEM_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_CHAVE_INVALIDA',
};
// O caminho de quem administra a conta (a página da chave, com o guia e o Billing). A equipe só lê o motivo.
const RESOLVER_DA_IA = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_COLOCAR_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_POR_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_TROCAR_CHAVE',
};
const resolverDaIa = computed(() => {
  const chave = RESOLVER_DA_IA[resumo.value?.iaNaoAtendeu?.motivo];
  return chave && podeColocarChave.value ? t(chave) : '';
});
const motivoDaIa = computed(() => {
  const nao = resumo.value?.iaNaoAtendeu;
  return nao && MOTIVO_DA_IA[nao.motivo]
    ? t(MOTIVO_DA_IA[nao.motivo], { nome: nao.nome })
    : '';
});

// Ao vivo: a agente atendeu, a ligação não acabou e as falas estão chegando a esta aba.
const falas = computed(
  () => ligacoesWaha.falas[resumo.value?.callId || ''] || []
);
const aoVivo = computed(
  () =>
    resumo.value?.agenteIa &&
    resumo.value.resultado === 'accepted' &&
    !resumo.value.encerrada &&
    falas.value.length > 0
);

const detalhe = computed(() => {
  if (motivoDaIa.value && ligacaoPerdida(resumo.value)) return motivoDaIa.value;
  const duracao = duracaoPorExtenso(resumo.value.duracao, t);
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
  if (caiu.value) return t('LIGACAO_NO_PAINEL.CONVERSA.CAIU');
  if (aoVivo.value) {
    return t('LIGACAO_NO_PAINEL.CONVERSA.AGENTE_NA_LIGACAO', {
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
  return t(CHAVES[resultado][video ? 'video' : 'voz']);
});

const icone = computed(() => {
  if (resumo.value.video) return 'i-ph-video-camera-fill';
  if (caiu.value) return 'i-ph-phone-disconnect-fill';
  if (deSaida.value) return 'i-ph-phone-outgoing-fill';
  return perdida.value ? 'i-ph-phone-x-fill' : 'i-ph-phone-incoming-fill';
});
</script>

<template>
  <div
    class="flex flex-col max-w-full py-2 ps-2 pe-3 rounded-[10px] shadow-[0_1px_0.5px_rgba(11,20,26,0.13)]"
    :class="[
      deSaida ? 'bg-[#D9FDD3] dark:bg-[#144D37]' : 'bg-white dark:bg-[#242626]',
      aoVivo ? 'w-[360px]' : 'w-[260px]',
    ]"
    data-ligacao-do-whatsapp
  >
    <div
      class="flex items-center gap-3"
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
    >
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
          v-if="aoVivo"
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
    <button
      v-if="resolverDaIa && ligacaoPerdida(resumo)"
      type="button"
      class="flex items-center gap-1.5 min-h-11 ps-[52px] text-start text-[13px] font-medium text-[#027EB5] dark:text-[#53BDEB] hover:underline focus-visible:underline"
      data-resolver-da-ia
      @click="colocarChave"
    >
      <span class="i-lucide-list-checks size-4 shrink-0" aria-hidden="true" />
      {{ resolverDaIa }}
    </button>

    <div
      v-if="aoVivo"
      class="flex flex-col gap-2 mt-2 pt-2 ps-1 border-t border-[#0A0A0A]/10 dark:border-white/10"
      data-falas-ao-vivo
    >
      <p
        class="flex items-center gap-1.5 m-0 text-[13px] font-medium text-[#008069] dark:text-[#25D366]"
      >
        <span
          class="size-2 rounded-full bg-[#25D366] motion-safe:animate-pulse"
          aria-hidden="true"
        />
        {{ t('LIGACAO_NO_PAINEL.CONVERSA.AO_VIVO') }}
      </p>
      <ol
        role="log"
        aria-live="polite"
        class="flex flex-col gap-1.5 m-0 p-0 list-none"
      >
        <li
          v-for="(fala, indice) in falas"
          :key="indice"
          class="text-[14px] leading-[20px] text-[#0A0A0A] dark:text-[#FAFAFA]"
        >
          <span
            class="font-medium"
            :class="
              fala.lado === 'agente'
                ? 'text-[#008069] dark:text-[#25D366]'
                : 'text-[#0A0A0A] dark:text-[#FAFAFA]'
            "
          >
            {{
              fala.lado === 'agente'
                ? `${resumo.agente}:`
                : t('LIGACAO_NO_PAINEL.CONVERSA.CLIENTE')
            }}
          </span>
          {{ fala.texto }}
        </li>
      </ol>
    </div>
  </div>
</template>
