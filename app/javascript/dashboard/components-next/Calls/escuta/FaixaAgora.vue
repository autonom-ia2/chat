<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  ACAO_DA_LINHA,
  acaoDaLinha,
  listaDeNomes,
  outrosOuvintes,
  tempoDecorrido,
} from './escuta';

// "Em ligação agora" (#3890): as ligações em andamento que a pessoa pode ouvir, antes dos filtros do histórico. Some
// quando não há nenhuma. Cada linha tem o Ouvir, ou o motivo de não haver Ouvir agora (sempre com o que acontece depois).
const props = defineProps({
  ligacoes: { type: Array, required: true },
  maximo: { type: Number, default: 3 },
  ouvindoId: { type: Number, default: null },
  playerAberto: { type: Boolean, default: true },
  emLigacao: { type: Boolean, default: false },
  eu: { type: Number, default: null },
  agora: { type: Number, required: true },
  celular: { type: Boolean, default: false },
});

const emit = defineEmits(['ouvir', 'abrir']);

const { t, locale } = useI18n();
const tx = (chave, valores) => t(`LIGACAO_NO_PAINEL.ESCUTA.${chave}`, valores);

const A = ACAO_DA_LINHA;

const linhas = computed(() =>
  props.ligacoes.map(linha => {
    const ouvintes = outrosOuvintes(linha.ouvintes, props.eu);
    const desde = linha.emEsperaDesde || linha.inicio;
    return {
      ...linha,
      acao: acaoDaLinha(linha, {
        ouvindoId: props.ouvindoId,
        emLigacao: props.emLigacao,
        eu: props.eu,
      }),
      espera: Boolean(linha.emEsperaDesde),
      tempo: desde ? tempoDecorrido((props.agora - desde) / 1000) : '',
      ouvintes: ouvintes.length
        ? tx('OUVINTES_NA_LINHA', {
            nomes: listaDeNomes(ouvintes, locale.value),
          })
        : '',
      atendeNome:
        linha.atende.nome ||
        tx(
          linha.atende.tipo === 'agente_ia' ? 'AGENTE_IA' : 'ALGUEM_DA_EQUIPE'
        ),
    };
  })
);

const estado = linha =>
  tx('ESTADO_E_TEMPO', {
    estado: linha.espera ? tx('NA_ESPERA') : tx('EM_LIGACAO'),
    tempo: linha.tempo,
  });

// No celular, o Ouvir fica na linha do cliente; o motivo de não ter Ouvir desce para baixo.
const ouvirNoTopo = linha => props.celular && linha.acao === A.OUVIR;
</script>

<template>
  <section
    class="flex flex-col gap-3 py-5 border-b border-n-weak"
    aria-labelledby="em-ligacao-agora"
  >
    <div class="flex items-center gap-2">
      <span
        class="size-2 rounded-full bg-n-teal-10 animate-pulse motion-reduce:animate-none"
        aria-hidden="true"
      />
      <h2
        id="em-ligacao-agora"
        class="mb-0 text-base font-medium text-n-slate-12"
      >
        {{ tx('AGORA_TITULO') }}
      </h2>
      <span
        class="px-2 py-0.5 rounded-md text-label-small bg-n-alpha-2 text-n-slate-11 tabular-nums"
      >
        {{ ligacoes.length }}
      </span>
    </div>
    <p class="mb-0 -mt-1 text-sm text-n-slate-11">{{ tx('AGORA_TEXTO') }}</p>

    <ul class="flex flex-col gap-2 mb-0 ps-0 list-none">
      <li
        v-for="linha in linhas"
        :key="linha.id"
        class="flex gap-3 p-3 rounded-xl outline outline-1"
        :class="[
          celular ? 'flex-col gap-2' : 'items-center',
          linha.acao === A.OUVINDO
            ? 'outline-n-iris-8 bg-n-iris-2'
            : 'outline-n-weak bg-n-solid-2',
        ]"
      >
        <!-- Cliente (no celular, com o estado, o tempo e o Ouvir na mesma linha) -->
        <div
          class="flex items-center gap-3 min-w-0"
          :class="celular ? '' : 'w-64 shrink-0'"
        >
          <Avatar
            :src="linha.cliente.avatar"
            :name="linha.cliente.nome"
            :size="36"
            rounded-full
          />
          <div class="min-w-0 flex-1">
            <p class="mb-0 text-sm font-medium text-n-slate-12 truncate">
              {{ linha.cliente.nome }}
            </p>
            <p
              class="mb-0 text-label-small truncate"
              :class="
                celular
                  ? linha.espera
                    ? 'text-n-amber-11'
                    : 'text-n-teal-11'
                  : 'text-n-slate-11'
              "
            >
              <template v-if="celular">
                {{
                  tx('ESTADO_E_CAIXA', {
                    estado: estado(linha),
                    caixa: linha.caixa,
                  })
                }}
              </template>
              <template v-else>{{ linha.caixa }}</template>
            </p>
          </div>
          <NextButton
            v-if="ouvirNoTopo(linha)"
            :label="tx('OUVIR')"
            :aria-label="tx('OUVIR_A', { nome: linha.cliente.nome })"
            icon="i-ph-headphones-bold"
            teal
            faded
            sm
            class="!h-11 shrink-0"
            @click="emit('ouvir', linha)"
          />
        </div>

        <!-- Quem atende, e quem mais está ouvindo -->
        <div class="flex items-center gap-1.5 min-w-0 flex-1 flex-wrap">
          <span class="text-label-small text-n-slate-10">{{ tx('COM') }}</span>
          <Avatar :name="linha.atendeNome" :size="20" rounded-full />
          <span class="text-sm text-n-slate-12 truncate">
            {{ linha.atendeNome }}
          </span>
          <span
            v-if="linha.atende.tipo === 'agente_ia'"
            class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-label-small bg-n-teal-3 text-n-teal-11"
          >
            <Icon icon="i-lucide-sparkles" class="size-3" />
            {{ tx('AGENTE_IA') }}
          </span>
          <span
            v-if="linha.ouvintes"
            class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-label-small bg-n-iris-3 text-n-iris-11"
          >
            <Icon icon="i-ph-headphones-bold" class="size-3" />
            {{ linha.ouvintes }}
          </span>
        </div>

        <!-- Estado e tempo (no computador) -->
        <span
          v-if="!celular"
          class="flex items-center gap-1.5 text-sm font-medium tabular-nums shrink-0"
          :class="linha.espera ? 'text-n-amber-11' : 'text-n-teal-11'"
        >
          <Icon
            v-if="linha.espera"
            icon="i-ph-music-notes-bold"
            class="size-4"
          />
          <span
            v-else
            class="size-2 rounded-full bg-current"
            aria-hidden="true"
          />
          {{ estado(linha) }}
        </span>

        <!-- A ação, ou por que não há ação agora -->
        <div
          v-if="!ouvirNoTopo(linha)"
          class="shrink-0 flex"
          :class="celular ? 'w-full' : 'w-56 justify-end'"
        >
          <span
            v-if="linha.acao === A.OUVINDO && playerAberto"
            class="inline-flex items-center gap-1.5 px-2 py-1 rounded-md text-sm font-medium bg-n-iris-3 text-n-iris-11"
          >
            <Icon icon="i-ph-headphones-bold" class="size-4" />
            {{ tx('VOCE_ESTA_OUVINDO') }}
          </span>
          <!-- A cor de quem ouve (iris) não existe no botão do design system: botão próprio, com o mesmo foco e toque -->
          <button
            v-else-if="linha.acao === A.OUVINDO"
            type="button"
            class="inline-flex items-center justify-center gap-2 h-11 px-4 rounded-lg text-sm font-medium bg-n-iris-3 text-n-iris-11 hover:bg-n-iris-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-iris-8"
            :class="celular && 'w-full'"
            @click="emit('abrir')"
          >
            <Icon icon="i-ph-headphones-bold" class="size-4" />
            {{ tx('OUVINDO_ABRIR') }}
          </button>
          <div
            v-else-if="linha.acao !== A.OUVIR"
            class="flex items-start gap-2 text-sm text-n-slate-11"
            :class="celular ? '' : 'max-w-56'"
          >
            <Icon
              :icon="
                linha.acao === A.SEM_RECURSO
                  ? 'i-ph-clock-bold'
                  : linha.acao === A.LOTADA
                    ? 'i-ph-users-three-bold'
                    : 'i-ph-phone-bold'
              "
              class="size-4 shrink-0 mt-0.5"
            />
            <span v-if="linha.acao === A.SEM_RECURSO">
              {{ tx('SEM_RECURSO') }}<br />{{ tx('SEM_RECURSO_2') }}
            </span>
            <span v-else-if="linha.acao === A.LOTADA">
              {{ tx('LOTADA', { count: maximo }) }}<br />{{ tx('LOTADA_2') }}
            </span>
            <span v-else>
              {{ tx('VOCE_EM_LIGACAO') }}<br />{{ tx('VOCE_EM_LIGACAO_2') }}
            </span>
          </div>
          <NextButton
            v-else
            :label="tx('OUVIR')"
            :aria-label="tx('OUVIR_A', { nome: linha.cliente.nome })"
            icon="i-ph-headphones-bold"
            teal
            faded
            class="!h-11 min-w-28"
            @click="emit('ouvir', linha)"
          />
        </div>
      </li>
    </ul>
  </section>
</template>
