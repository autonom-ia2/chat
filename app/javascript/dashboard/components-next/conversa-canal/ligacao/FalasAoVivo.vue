<script setup>
// #3530: o que a agente de IA e o cliente estão dizendo, enquanto as falas chegam a esta aba (voice_call.fala). Sem
// fala ainda (a aba abriu no meio da ligação ou ninguém falou), diz o que vai aparecer aqui.
// #3606 (P6): as falas vêm também do servidor, com a ligação (quem abre a conversa no meio dela vê o que já foi dito),
// e não somem quando a ligação termina: viram "Tudo o que foi dito", com o resumo em cima quando ele fica pronto, até a
// gravação e o resumo dela assumirem a linha. Ordem de quem lê: o resumo, o que acontece com a gravação (o slot, onde o
// player nasce) e as falas, para a troca pela gravação não fazer o balão pular.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { useConversaDaTela } from '../conversaDaTela';
import ChaveDoResumo from './ChaveDoResumo.vue';
import ResumoSemFazer from './ResumoSemFazer.vue';
import {
  PROBLEMAS_DA_CHAVE,
  RESUMO_SEM_FAZER,
  falasDaAgente,
  nomeNaFala,
} from './ligacao';
import { useResumoPedido } from './useResumoPedido';

const props = defineProps({
  callId: { type: String, default: '' },
  // O id da ligação no painel, para pedir o resumo de novo.
  ligacaoId: { type: Number, default: null },
  agente: { type: String, default: '' },
  // A ligação terminou: "Tudo o que foi dito", sem o "ao vivo".
  encerrada: { type: Boolean, default: false },
  // As falas guardadas no servidor (`falas_ao_vivo` da ligação).
  doServidor: { type: Array, default: () => [] },
  // O resumo da ligação ({ estado, quis, combinado, motivo }), quando o servidor já o fez das falas. `motivo` (#3748):
  // na ligação feita pela empresa, `quis` é o motivo de ter ligado.
  resumo: { type: Object, default: null },
  conversationId: { type: Number, default: null },
});
// "Ver tudo" aberto: a linha da ligação segura as falas enquanto a pessoa lê, mesmo que a gravação chegue.
const aberta = defineModel('aberta', { type: Boolean, default: false });

const { t } = useI18n();
const ligacoesWaha = useLigacoesWahaStore();
const falas = computed(() =>
  falasDaAgente(props.doServidor, ligacoesWaha.falas[props.callId])
);
// O cliente pelo nome ("Carlos:"), como a agente; "Cliente:" só quando o nome não chega.
const conversa = useConversaDaTela();
const cliente = computed(() => {
  const nome = nomeNaFala(conversa.value?.meta?.sender?.name);
  return nome ? `${nome}:` : t('LIGACAO_NO_PAINEL.CONVERSA.CLIENTE');
});

// Longa: encerrada, as primeiras falas e "Ver mais"; ao vivo, as últimas (o que está sendo dito agora) e "Ver o
// começo". Assim uma ligação de 10 minutos não estica o balão por várias telas.
const FALAS_CURTAS = 6;
const visiveis = computed(() => {
  if (aberta.value || falas.value.length <= FALAS_CURTAS) return falas.value;
  return props.encerrada
    ? falas.value.slice(0, FALAS_CURTAS)
    : falas.value.slice(-FALAS_CURTAS);
});
const sobram = computed(() => falas.value.length - FALAS_CURTAS);
const rotuloDoBotao = computed(() => {
  if (aberta.value) return t('LIGACAO_NO_PAINEL.GRAVACAO.ESCONDER_FALAS');
  return props.encerrada
    ? t('LIGACAO_NO_PAINEL.CONVERSA.VER_MAIS_FALAS', { n: sobram.value })
    : t('LIGACAO_NO_PAINEL.CONVERSA.VER_O_COMECO', { n: sobram.value });
});
// "Tentar de novo" e "Tentar agora": o mesmo pedido da gravação. Logo depois do toque, "fazendo" até o servidor mandar
// o estado novo do resumo.
const {
  pedido,
  pedindo,
  pedidoFalhou,
  tentou,
  pedir: tentarDeNovo,
} = useResumoPedido(
  () => props.ligacaoId,
  computed(() => ({ resumo: props.resumo?.estado, resumoEm: props.resumo?.em }))
);
const estadoDoResumo = computed(() =>
  pedido.value ? 'fazendo' : props.resumo?.estado
);
const resumoPronto = computed(
  () => estadoDoResumo.value === 'pronto' && Boolean(props.resumo.quis)
);
// #3759: com o resumo pronto, o que foi dito fica atrás de "Ver tudo o que foi dito", como na ligação gravada: o resumo é
// o que a pessoa lê primeiro. Sem resumo (fazendo, parado), as falas são o que há, e ficam abertas.
const comResumoPronto = computed(() => props.encerrada && resumoPronto.value);
const recolhidas = computed(() => comResumoPronto.value && !aberta.value);
// O servidor marca "fazendo" ao pedir o resumo das falas, no fim da ligação: só então a linha promete. Sem estado,
// nada é prometido (o "fazendo" preso vira "não deu" no servidor, #3565).
const fazendoResumo = computed(
  () => props.encerrada && estadoDoResumo.value === 'fazendo'
);
// O resumo parou: pela chave da conta, quem resolve e o botão (o mesmo da gravação); "não deu" ou sem resumo, o aviso
// com "Tentar de novo" ou "Resumir". O que foi dito continua logo abaixo. Sem o id da ligação, não há como pedir.
const chaveParada = computed(() =>
  props.encerrada && PROBLEMAS_DA_CHAVE.includes(estadoDoResumo.value)
    ? estadoDoResumo.value
    : null
);
const resumoSemFazer = computed(() =>
  props.encerrada &&
  props.ligacaoId &&
  RESUMO_SEM_FAZER.includes(estadoDoResumo.value)
    ? estadoDoResumo.value
    : null
);
</script>

<template>
  <div
    class="flex flex-col gap-2 mt-2 pt-2 ps-1 border-t border-[#0A0A0A]/10 dark:border-white/10"
    data-falas-ao-vivo
  >
    <!-- O resumo das falas, com a mesma cara do resumo da gravação (o valor vem primeiro). -->
    <div
      v-if="encerrada && resumoPronto"
      class="flex flex-col gap-1.5 pb-1"
      data-resumo-das-falas
    >
      <div
        class="flex items-center gap-1.5 text-[13px] font-medium text-[#008069] dark:text-[#21C063]"
      >
        <span class="i-lucide-sparkles size-4" aria-hidden="true" />
        {{ t('LIGACAO_NO_PAINEL.GRAVACAO.RESUMO_TITULO') }}
      </div>
      <ul
        class="m-0 ps-5 flex flex-col gap-1 list-disc marker:text-[#8696A0] text-[14px] leading-[20px] text-[#0A0A0A] dark:text-[#FAFAFA]"
      >
        <li>
          <b class="font-medium me-1">
            {{
              resumo.motivo
                ? t('LIGACAO_NO_PAINEL.GRAVACAO.MOTIVO')
                : t('LIGACAO_NO_PAINEL.GRAVACAO.QUIS')
            }}
          </b>
          <span>{{ resumo.quis }}</span>
        </li>
        <li v-if="resumo.combinado">
          <b class="font-medium me-1">
            {{ t('LIGACAO_NO_PAINEL.GRAVACAO.COMBINADO') }}
          </b>
          <span>{{ resumo.combinado }}</span>
        </li>
      </ul>
    </div>
    <p
      v-else-if="fazendoResumo"
      class="m-0 flex items-start gap-1.5 pb-1 text-[13px] leading-[18px] text-[#3B3B3B] dark:text-[#D1D1D1]"
      role="status"
      data-resumo-a-caminho
    >
      <span
        class="i-lucide-sparkles size-4 shrink-0 mt-px text-[#008069] dark:text-[#21C063]"
        aria-hidden="true"
      />
      <span>{{ t('LIGACAO_NO_PAINEL.GRAVACAO.FAZENDO') }}</span>
    </p>
    <ChaveDoResumo
      v-else-if="chaveParada"
      :resumo="chaveParada"
      :conversation-id="conversationId"
      :pedindo="pedindo"
      :pedido-falhou="pedidoFalhou"
      :tentou="tentou"
      class="mb-1"
      @tentar="tentarDeNovo"
    />
    <ResumoSemFazer
      v-else-if="resumoSemFazer"
      :resumo="resumoSemFazer"
      :pedindo="pedindo"
      :pedido-falhou="pedidoFalhou"
      :tentou="tentou"
      class="pb-1"
      @tentar="tentarDeNovo"
    />
    <slot />
    <button
      v-if="comResumoPronto"
      type="button"
      class="self-start inline-flex items-center gap-1 min-h-11 -my-2 px-0 bg-transparent text-[14px] font-medium text-[#008069] dark:text-[#25D366]"
      :aria-expanded="aberta"
      data-ver-o-que-foi-dito
      @click="aberta = !aberta"
    >
      <span
        class="size-4"
        :class="aberta ? 'i-ph-caret-up-bold' : 'i-ph-caret-down-bold'"
        aria-hidden="true"
      />
      {{
        aberta
          ? t('LIGACAO_NO_PAINEL.GRAVACAO.ESCONDER_FALAS')
          : t('LIGACAO_NO_PAINEL.GRAVACAO.VER_FALAS')
      }}
    </button>
    <p
      v-if="!comResumoPronto"
      class="flex items-center gap-1.5 m-0 text-[13px] font-medium"
      :class="
        encerrada
          ? 'text-[#3B3B3B] dark:text-[#D1D1D1]'
          : 'text-[#008069] dark:text-[#25D366]'
      "
    >
      <span
        v-if="encerrada"
        class="i-ph-chats-circle-bold size-4"
        aria-hidden="true"
      />
      <span
        v-else
        class="size-2 rounded-full bg-[#25D366] motion-safe:animate-pulse"
        aria-hidden="true"
      />
      {{
        encerrada
          ? t('LIGACAO_NO_PAINEL.CONVERSA.TUDO_O_QUE_FOI_DITO')
          : t('LIGACAO_NO_PAINEL.CONVERSA.AO_VIVO')
      }}
    </p>
    <p
      v-if="!falas.length && !encerrada"
      class="m-0 text-[13px] leading-[18px] text-[#0A0A0A]/70 dark:text-[#FAFAFA]/70"
      data-falas-esperando
    >
      {{ t('LIGACAO_NO_PAINEL.CONVERSA.AO_VIVO_ESPERANDO', { nome: agente }) }}
    </p>
    <button
      v-if="sobram > 0 && !encerrada"
      type="button"
      class="self-start inline-flex items-center gap-1 min-h-11 -my-2 px-0 bg-transparent text-[14px] font-medium text-[#008069] dark:text-[#25D366]"
      :aria-expanded="aberta"
      data-ver-todas-as-falas
      @click="aberta = !aberta"
    >
      <span
        class="size-4"
        :class="aberta ? 'i-ph-caret-down-bold' : 'i-ph-caret-up-bold'"
        aria-hidden="true"
      />
      {{ rotuloDoBotao }}
    </button>
    <ol
      v-if="!recolhidas"
      :role="encerrada ? undefined : 'log'"
      :aria-live="encerrada ? undefined : 'polite'"
      class="flex flex-col gap-1.5 m-0 p-0 list-none"
    >
      <li
        v-for="(fala, indice) in visiveis"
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
          {{ fala.lado === 'agente' ? `${nomeNaFala(agente)}:` : cliente }}
        </span>
        {{ fala.texto }}
      </li>
    </ol>
    <button
      v-if="sobram > 0 && encerrada && !comResumoPronto"
      type="button"
      class="self-start inline-flex items-center gap-1 min-h-11 -my-2 px-0 bg-transparent text-[14px] font-medium text-[#008069] dark:text-[#25D366]"
      :aria-expanded="aberta"
      data-ver-todas-as-falas
      @click="aberta = !aberta"
    >
      <span
        class="size-4"
        :class="aberta ? 'i-ph-caret-up-bold' : 'i-ph-caret-down-bold'"
        aria-hidden="true"
      />
      {{ rotuloDoBotao }}
    </button>
  </div>
</template>
