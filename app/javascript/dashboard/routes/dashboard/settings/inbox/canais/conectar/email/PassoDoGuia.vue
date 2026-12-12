<script setup>
// #3793 PR 5 — um passo do guia da chave (Google ou Microsoft): onde a pessoa está ("Chave do Google · 2 de 5"), o que
// fazer, em ordem e com os botões que abrem a tela certa do console, e o "Feito, próximo passo". O passo é no
// computador: no celular, a tela diz isso e manda o link para o e-mail da própria pessoa. Toda tela tem a saída de quem
// travou: pedir ajuda com este passo.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useBranding } from 'shared/composables/useBranding';
import { abrirEmail } from '../../adicionar/abrirEmail';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import CampoDeCopiar from './CampoDeCopiar.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';

const props = defineProps({
  // "Chave do Google", "Chave da Microsoft".
  rotulo: { type: String, required: true },
  n: { type: Number, default: 0 },
  total: { type: Number, default: 0 },
  titulo: { type: String, required: true },
  texto: { type: String, default: '' },
  // [{ texto, link?: { href, rotulo }, copiar?: valor }]: cada item vira uma linha numerada.
  itens: { type: Array, default: () => [] },
  // O rótulo do botão principal. Vazio: a tela traz o dela (um formulário, por exemplo).
  feito: { type: String, default: '' },
  carregando: { type: Boolean, default: false },
  anterior: { type: Boolean, default: false },
  email: { type: String, default: '' },
  motivoDaAjuda: { type: String, default: 'PASSO' },
  semAjuda: { type: Boolean, default: false },
  // O resumo do guia (g0, m0): marcadores, sem número, para não competir com a contagem das partes.
  marcadores: { type: Boolean, default: false },
  // A pergunta do rodapé de ajuda. Vazio: "Não é você quem cria, ou travou?".
  perguntaDaAjuda: { type: String, default: '' },
  // O aviso "este passo é no computador" (só no celular). Desligado nas telas cuja ação funciona no celular: entrar,
  // mandar o pedido pelo WhatsApp.
  noComputador: { type: Boolean, default: true },
});
const emit = defineEmits(['feito', 'anterior']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const eu = useMapGetter('getCurrentUser');
const { installationName } = useBranding();

// O link da jornada no computador: sem o e-mail no endereço (ele fica na aba); lá, a pessoa digita de novo.
const mandarLink = () => {
  const { href } = router.resolve({
    name: 'settings_inboxes_page_channel',
    params: { accountId: route.params.accountId, sub_page: 'email' },
  });
  const link = `${window.location.origin}${href}`;
  const assunto = t('CONECTAR_EMAIL.GUIA.LINK_ASSUNTO', {
    marca: installationName.value || '',
  });
  const corpo = t('CONECTAR_EMAIL.GUIA.LINK_CORPO', { link });
  abrirEmail(
    `mailto:${eu.value?.email || ''}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(corpo)}`
  );
};

const contagem = computed(() =>
  props.total
    ? t('CONECTAR_EMAIL.GUIA.N_DE_TOTAL', { n: props.n, total: props.total })
    : ''
);
</script>

<template>
  <section
    data-passo-do-guia
    class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
  >
    <div
      v-if="noComputador"
      data-no-computador
      class="flex flex-col gap-2 p-4 rounded-2xl bg-n-blue-2 ring-1 ring-inset ring-n-blue-6 sm:hidden"
    >
      <p
        class="flex items-center gap-2 m-0 text-base font-semibold text-n-slate-12"
      >
        <span class="i-lucide-monitor size-5 shrink-0" aria-hidden="true" />
        {{ $t('CONECTAR_EMAIL.GUIA.NO_COMPUTADOR') }}
      </p>
      <button
        type="button"
        data-mandar-link
        class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="mandarLink"
      >
        <span class="i-lucide-mail size-4 shrink-0" aria-hidden="true" />
        {{ $t('CONECTAR_EMAIL.GUIA.MANDAR_LINK') }}
      </button>
    </div>

    <header class="flex flex-col gap-2">
      <p
        data-onde-estou
        class="flex items-center gap-2 m-0 text-sm font-semibold text-n-slate-11"
      >
        <span class="i-lucide-key-round size-4 shrink-0" aria-hidden="true" />
        {{ rotulo }}
        <template v-if="contagem">
          <span class="rounded-full size-1 bg-current" aria-hidden="true" />
          {{ contagem }}
        </template>
      </p>
      <h2
        class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12 text-balance"
      >
        {{ titulo }}
      </h2>
      <p v-if="texto" class="m-0 text-base leading-relaxed text-n-slate-11">
        {{ texto }}
      </p>
    </header>

    <slot name="antes" />

    <ol
      v-if="itens.length"
      class="flex flex-col p-0 m-0 list-none"
      :class="marcadores ? 'gap-3' : 'gap-5'"
    >
      <li
        v-for="(item, indice) in itens"
        :key="indice"
        data-item-do-passo
        class="flex gap-4"
      >
        <span
          v-if="marcadores"
          class="mt-2.5 ms-2 rounded-full shrink-0 size-2 bg-n-slate-10"
          aria-hidden="true"
        />
        <span
          v-else
          class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8 bg-n-alpha-2 text-n-slate-12"
          aria-hidden="true"
        >
          {{ indice + 1 }}
        </span>
        <div
          class="flex flex-col flex-1 min-w-0 gap-3"
          :class="marcadores ? '' : 'pt-1'"
        >
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            {{ item.texto }}
          </p>
          <a
            v-if="item.link"
            data-abrir-console
            :href="item.link.href"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex items-center self-start justify-center gap-2 px-5 text-base font-semibold transition min-h-12 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          >
            {{ item.link.rotulo }}
            <span
              class="i-lucide-external-link size-4 shrink-0"
              aria-hidden="true"
            />
          </a>
          <CampoDeCopiar v-if="item.copiar" :valor="item.copiar" />
        </div>
      </li>
    </ol>

    <slot />

    <div
      v-if="feito || anterior"
      class="flex flex-col-reverse gap-3 pt-2 sm:flex-row sm:items-center"
    >
      <button
        v-if="anterior"
        type="button"
        data-passo-anterior
        class="inline-flex items-center justify-center gap-1.5 px-3 text-base font-semibold rounded-xl min-h-12 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="emit('anterior')"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ $t('CONECTAR_EMAIL.GUIA.PASSO_ANTERIOR') }}
      </button>
      <BotaoDaJornada
        v-if="feito"
        data-feito
        seta
        :class="anterior ? 'sm:ms-auto' : ''"
        :carregando="carregando"
        :rotulo="feito"
        @click="emit('feito')"
      />
    </div>

    <slot name="rodape" />

    <footer
      v-if="!semAjuda"
      class="flex flex-col gap-1 pt-4 border-t border-n-weak sm:flex-row sm:items-center sm:gap-3"
    >
      <span class="text-base text-n-slate-11">
        {{ perguntaDaAjuda || $t('CONECTAR_EMAIL.GUIA.NAO_E_VOCE') }}
      </span>
      <AjudaDoEmail
        discreto
        :motivo="motivoDaAjuda"
        :email="email"
        :passo="titulo"
      />
    </footer>
  </section>
</template>
