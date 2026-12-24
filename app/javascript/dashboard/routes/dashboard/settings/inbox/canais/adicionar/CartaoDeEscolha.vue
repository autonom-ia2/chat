<script setup>
// #3649 — um canal para ligar, no desenho dos cartões da lista de Canais: o logo da marca no quadrado neutro, o nome, uma
// frase de gente e uma ação. O cartão inteiro é o link para o formulário do canal; o "botão" dentro dele é só o desenho da
// ação, para não haver um controle dentro de outro.
// O cartão é uma subgrade da grade de fora (grid-rows-subgrid, três faixas: quem é, o que faz, a ação). Assim, numa fileira,
// as frases começam e os botões caem na mesma altura, mesmo quando um texto quebra em mais linhas.
// Nos cartões pequenos o nome fica embaixo do logo, alinhado pelo topo: a primeira linha de todos os nomes da fileira cai
// na mesma altura, mesmo quando um nome quebra em duas linhas.
// Canal não liberado na conta: o cartão não leva a lugar nenhum e traz "Pedir para liberar", com o aviso embaixo do botão
// (na faixa do botão, para não empurrar os botões dos outros cartões da fileira).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import LogoDoCanal from '../LogoDoCanal.vue';
import AvisoDoEndereco from './AvisoDoEndereco.vue';
import { DESTAQUE_DO_CANAL } from './destaqueDoCanal';

const props = defineProps({
  canal: { type: Object, required: true },
  destino: { type: Object, required: true },
  // O rótulo do botão, quando muda com a instalação (o WhatsApp oficial entra pelo Facebook só onde há o aplicativo).
  rotuloDoBotao: { type: String, default: '' },
  grande: { type: Boolean, default: false },
  // Depois do "Pedir para liberar": o endereço da equipe, para quem não viu o e-mail abrir.
  enderecoDaAjuda: { type: String, default: '' },
});

const emit = defineEmits(['pedirParaLiberar']);

const { t } = useI18n();
const base = computed(
  () => `CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CANAL.${props.canal.id.toUpperCase()}`
);
const id = computed(() => `novo-canal-${props.canal.id}`);
const botao = computed(() => props.rotuloDoBotao || t(`${base.value}.BOTAO`));
</script>

<template>
  <li
    class="relative grid grid-rows-subgrid row-span-3 gap-y-0 rounded-2xl bg-n-solid-1 shadow-sm ring-1 ring-inset transition"
    :class="[
      grande ? 'p-6' : 'p-5',
      canal.liberado
        ? 'ring-n-weak dark:ring-n-slate-6 hover:shadow-md hover:ring-n-slate-7 focus-within:shadow-md'
        : 'ring-n-weak dark:ring-n-slate-6',
    ]"
    :data-canal-novo="canal.id"
    :data-guia="DESTAQUE_DO_CANAL[canal.chave]"
    :data-nao-liberado="canal.liberado ? undefined : ''"
  >
    <router-link
      v-if="canal.liberado"
      :to="destino"
      :aria-labelledby="`${id}-nome ${id}-acao`"
      :aria-describedby="`${id}-texto`"
      data-escolher
      class="absolute inset-0 rounded-2xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
    />

    <div
      class="flex pointer-events-none"
      :class="grande ? 'items-start gap-4' : 'flex-col items-start gap-3'"
    >
      <LogoDoCanal :caixa="canal.caixa" :icone="canal.icone" :grande="grande" />
      <div class="flex flex-col min-w-0 gap-0.5">
        <h3
          :id="`${id}-nome`"
          class="m-0 font-semibold text-n-slate-12"
          :class="grande ? 'text-lg' : 'text-base'"
        >
          {{ canal.titulo || $t(`${base}.TITULO`) }}
        </h3>
        <p v-if="grande" class="m-0 text-sm text-n-slate-11">
          {{ $t(`${base}.SUB`) }}
        </p>
      </div>
    </div>

    <div
      :id="`${id}-texto`"
      class="flex flex-col pointer-events-none"
      :class="grande ? 'pt-5 gap-3' : 'pt-3 gap-2'"
    >
      <ul v-if="canal.pontos" class="flex flex-col gap-2.5 p-0 m-0 list-none">
        <li
          v-for="ponto in canal.pontos"
          :key="ponto.chave"
          class="flex items-start gap-2.5 text-sm text-n-slate-12"
          :data-ponto="ponto.chave"
        >
          <span
            class="mt-0.5 size-4 shrink-0"
            :class="
              ponto.bom
                ? 'i-lucide-circle-check text-n-teal-10'
                : 'i-lucide-info text-n-slate-10'
            "
            aria-hidden="true"
          />
          {{ $t(`${base}.PONTOS.${ponto.chave}`) }}
        </li>
      </ul>
      <p v-else class="m-0 text-sm text-n-slate-11">
        {{ $t(`${base}.TEXTO`) }}
      </p>
    </div>

    <div :class="grande ? 'pt-6' : 'pt-5'">
      <span
        v-if="canal.liberado"
        :id="`${id}-acao`"
        aria-hidden="true"
        class="inline-flex items-center justify-center w-full gap-2 text-sm font-semibold transition pointer-events-none whitespace-nowrap min-h-11 rounded-xl text-n-blue-11 ring-1 ring-inset ring-n-blue-7"
        :class="grande ? 'px-4 bg-n-blue-2' : 'px-3 bg-n-solid-1'"
      >
        {{ botao }}
        <!-- A seta só nos cartões grandes: nos de quatro por fileira ela empurrava o texto para duas linhas. -->
        <span
          v-if="grande"
          class="i-lucide-arrow-right size-4 rtl:rotate-180"
        />
      </span>
      <div v-else class="flex flex-col gap-2">
        <button
          type="button"
          data-pedir-para-liberar
          class="inline-flex items-center justify-center w-full gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          @click="emit('pedirParaLiberar', canal)"
        >
          <span class="i-lucide-life-buoy size-4" aria-hidden="true" />
          {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.NAO_LIBERADO.BOTAO') }}
        </button>
        <!-- Depois do pedido, só o aviso: as duas frases empilhadas escondiam o endereço. -->
        <p
          v-if="!enderecoDaAjuda"
          class="m-0 text-xs text-n-slate-11"
          data-nao-liberado-texto
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.NAO_LIBERADO.TEXTO') }}
        </p>
        <AvisoDoEndereco v-if="enderecoDaAjuda" :endereco="enderecoDaAjuda" />
      </div>
      <!-- Algo a mais embaixo da ação (o WhatsApp oficial abre aqui as outras formas de conectar). Fica acima do link que
           cobre o cartão, para ser tocável. -->
      <div v-if="$slots.alem" class="relative z-10 pt-3">
        <slot name="alem" />
      </div>
    </div>
  </li>
</template>
