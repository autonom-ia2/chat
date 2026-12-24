<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { fraseDaCondicao, nomeDoCatalogo } from '../frases';
import { resumo, ALGUMA } from '../condicoes';

// #3482 — o "Só se" dito numa frase, com o "e" e o "ou" em destaque: o que vai
// rodar, para quem não confia em ler as linhas e os grupos. O grupo vem numa
// peça só, sem parênteses.
const props = defineProps({
  filtros: { type: Array, required: true },
  catalogo: { type: Object, required: true },
  rotulo: { type: Boolean, default: true },
});

const { t } = useI18n();
const P = 'AUTOMACAO_LIVRE.E_OU';
const ligacao = modo =>
  t(`${P}.${modo === ALGUMA ? 'LIGACAO_OU' : 'LIGACAO_E'}`);
// Depois do "e", a frase continua em minúscula.
const emenda = ({ texto, nosso }, indice) =>
  indice && nosso ? texto.charAt(0).toLowerCase() + texto.slice(1) : texto;
const dados = computed(() =>
  resumo(props.filtros, condicao => ({
    texto: fraseDaCondicao(condicao, props.catalogo, t),
    nosso: nomeDoCatalogo(condicao.campo?.$valor, props.catalogo),
  }))
);
</script>

<template>
  <div
    data-resumo-das-condicoes
    class="flex flex-col gap-1.5"
    :class="
      rotulo
        ? 'px-4 py-3 rounded-xl bg-n-alpha-2'
        : 'p-4 border rounded-2xl border-n-weak bg-n-solid-1'
    "
  >
    <span v-if="rotulo" class="text-sm font-medium text-n-slate-11">
      {{ $t(`${P}.RESUMO`) }}
    </span>
    <p class="mb-0 text-base leading-7 text-n-slate-12">
      <template v-for="(parte, indice) in dados.partes" :key="indice">
        <strong
          v-if="indice"
          data-ligacao
          class="mx-1.5 px-1.5 rounded-md bg-n-violet-3 text-n-violet-11"
        >
          {{ ligacao(dados.modo) }}
        </strong>
        <span
          v-if="parte.grupo"
          data-resumo-grupo
          class="inline-block px-2.5 py-0.5 rounded-lg bg-n-solid-1 border border-n-weak"
        >
          <span class="sr-only">{{ $t(`${P}.GRUPO_ABRE`) }}</span>
          <template
            v-for="(filha, posicao) in parte.grupo.partes"
            :key="posicao"
          >
            <strong
              v-if="posicao"
              data-ligacao
              class="mx-1.5 px-1.5 rounded-md bg-n-violet-3 text-n-violet-11"
            >
              {{ ligacao(parte.grupo.modo) }}
            </strong>
            <span>{{ emenda(filha.frase, posicao) }}</span>
          </template>
          <span class="sr-only">{{ $t(`${P}.GRUPO_FECHA`) }}</span>
        </span>
        <span v-else>{{ emenda(parte.frase, indice) }}</span>
      </template>
    </p>
  </div>
</template>
