<script setup>
// #3669 — a Visão geral do canal conectado. Diz primeiro se o canal funciona; o que deu errado já está no topo, com o passo
// para resolver, e a conexão de hoje (QR, saúde da conta) vem logo abaixo, no slot. Depois, um cartão clicável por parte
// (#3776: só no celular e no tablet; no computador o menu preso à esquerda já leva às partes).
// Neste PR o cartão diz o que a parte tem; o resumo com os dados de cada parte entra no PR que refaz aquela parte.
import { computed, nextTick, ref, watch } from 'vue';
import { ESTADOS } from '../canais/estadoDoCanal';
import { VISAO_GERAL } from './partesDoCanal';
import { useVoltaDeQuemVeioDoAgente } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useVoltaAoAgente';

const props = defineProps({
  estado: { type: String, required: true },
  partes: { type: Array, required: true },
  destino: { type: Function, required: true },
  // A conexão logo abaixo pede algo (o QR Code, o número certo): "Está funcionando" não aparece junto.
  conexaoComProblema: { type: Boolean, default: false },
  // Sem sinal para afirmar (API, Telegram, SMS…) ou com a saúde logo abaixo (oficial, Twilio): "Está funcionando" não
  // aparece (#3669, A1).
  semFraseDeFuncionando: { type: Boolean, default: false },
  // Sem sinal para afirmar: { texto, rotulo, para }, a frase que diz como conferir e o passo se não der (e-mail, A9).
  fraseNeutra: { type: Object, default: null },
  // #3793 PR 7: o problema está todo no cartão do topo e não há nada embaixo (o e-mail parado): no computador, o
  // título "Visão geral" sozinho parece uma tela vazia, então fica só para leitor de tela.
  soOTopo: { type: Boolean, default: false },
});

// O botão do topo ("Conectar de novo", "Ver o que fazer") leva até a conexão, logo abaixo.
const conexao = ref(null);
const focarConexao = () => {
  const menosMovimento = window.matchMedia?.(
    '(prefers-reduced-motion: reduce)'
  ).matches;
  conexao.value?.scrollIntoView({
    block: 'start',
    behavior: menosMovimento ? 'auto' : 'smooth',
  });
  conexao.value?.focus({ preventScroll: true });
};
defineExpose({ focarConexao });

// #4147: quem veio do agente já tocou em "Conectar o WhatsApp": a tela abre no QR Code, sem pedir o mesmo toque de novo.
const veioDoAgente = Boolean(useVoltaDeQuemVeioDoAgente());
const parar = watch(
  () => props.conexaoComProblema,
  async pede => {
    if (!pede || !veioDoAgente) return;
    parar();
    await nextTick();
    focarConexao();
  }
);

const outrasPartes = computed(() =>
  props.partes.filter(({ chave }) => chave !== VISAO_GERAL)
);
</script>

<template>
  <div class="flex flex-col gap-6" data-visao-geral>
    <header class="contents lg:flex lg:flex-col lg:gap-1">
      <!-- #3776: no celular o nome e a linha da parte já estão no TrocarDeParte, logo acima: o nome fica só para leitor
           de tela, e a frase só no computador. -->
      <h2
        class="m-0 text-2xl font-semibold sr-only text-n-slate-12"
        :class="{ 'lg:not-sr-only': !soOTopo }"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.VISAO.TITULO') }}
      </h2>
      <p v-if="!soOTopo" class="hidden m-0 text-base text-n-slate-11 lg:block">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.VISAO.FRASE') }}
      </p>
    </header>

    <slot name="aviso" />

    <div
      v-if="
        estado === ESTADOS.FUNCIONANDO &&
        !conexaoComProblema &&
        !semFraseDeFuncionando
      "
      class="flex items-start gap-4 p-5 rounded-2xl bg-n-teal-3 ring-1 ring-inset ring-n-teal-6"
      data-funcionando
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-teal-11"
        aria-hidden="true"
      >
        <span class="i-lucide-check size-4" />
      </span>
      <div class="flex flex-col gap-0.5">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.VISAO.FUNCIONANDO') }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.VISAO.FUNCIONANDO_APOIO') }}
        </p>
      </div>
    </div>

    <div
      v-if="
        estado === ESTADOS.FUNCIONANDO && semFraseDeFuncionando && fraseNeutra
      "
      class="flex items-start gap-4 p-5 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-frase-neutra
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-slate-11"
        aria-hidden="true"
      >
        <span class="i-lucide-mail-check size-4" />
      </span>
      <div class="flex flex-col items-start gap-3">
        <p class="m-0 text-sm text-n-slate-11">{{ fraseNeutra.texto }}</p>
        <router-link
          :to="fraseNeutra.para"
          data-passo-neutro
          class="inline-flex items-center gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        >
          {{ fraseNeutra.rotulo }}
        </router-link>
      </div>
    </div>

    <!-- As abas de antes trazem a própria margem; aqui elas alinham com a coluna. -->
    <div
      ref="conexao"
      tabindex="-1"
      class="-mx-6 outline-none empty:hidden [&:has(>div:empty)]:hidden scroll-mt-6"
    >
      <slot />
    </div>

    <section
      v-if="outrasPartes.length"
      class="flex flex-col gap-3 lg:hidden"
      data-resumo-das-partes
    >
      <h3 class="m-0 text-sm font-semibold text-n-slate-11">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.VISAO.RESUMO') }}
      </h3>
      <ul class="grid gap-3 p-0 m-0 list-none sm:grid-cols-2 xl:grid-cols-3">
        <li v-for="parte in outrasPartes" :key="parte.chave">
          <router-link
            :to="destino(parte.chave)"
            :data-resumo="parte.chave"
            class="flex items-start h-full gap-3 p-4 transition shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 hover:ring-n-blue-8 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            <span
              class="size-5 shrink-0 mt-0.5 text-n-slate-11"
              :class="parte.icone"
              aria-hidden="true"
            />
            <span class="flex flex-col flex-1 min-w-0 gap-0.5">
              <span class="text-base font-semibold text-n-slate-12">
                {{
                  $t(`CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${parte.chave}.NOME`)
                }}
              </span>
              <span class="text-sm text-n-slate-11">
                {{
                  $t(
                    `CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${parte.chave}.${parte.descricao || 'DESCRICAO'}`
                  )
                }}
              </span>
            </span>
            <span
              class="i-lucide-chevron-right size-4 shrink-0 mt-1 text-n-blue-11 rtl:rotate-180"
              aria-hidden="true"
            />
          </router-link>
        </li>
      </ul>
    </section>
  </div>
</template>
