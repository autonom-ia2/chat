<script setup>
// #3793 PR 5 — "Como você abre o seu e-mail?": quando a descoberta não achou, ou achou errado, a pessoa diz pelo que
// ela vê no dia a dia (Gmail, Outlook, o site da hospedagem), sem precisar saber o que é IMAP.
import { useContextoDoEmail } from './contexto';

const emit = defineEmits(['escolheu']);
const ctx = useContextoDoEmail();

const OPCOES = [
  { chave: 'gmail', icone: 'i-woot-gmail', rotulo: 'GMAIL' },
  { chave: 'outlook', icone: 'i-woot-outlook', rotulo: 'OUTLOOK' },
  { chave: 'site', icone: 'i-lucide-globe', rotulo: 'SITE' },
  { chave: 'nao_sei', icone: 'i-lucide-circle-help', rotulo: 'NAO_SEI' },
];
</script>

<template>
  <section
    data-onde-fica
    class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
  >
    <div class="flex flex-col gap-1.5">
      <h2
        class="m-0 text-2xl font-semibold tracking-tight break-words text-n-slate-12 text-balance"
      >
        {{ $t('CONECTAR_EMAIL.ONDE.TITULO', { email: ctx.email.value }) }}
      </h2>
      <p class="m-0 text-base text-n-slate-11">
        {{ $t('CONECTAR_EMAIL.ONDE.APOIO') }}
      </p>
    </div>
    <ul class="grid grid-cols-1 gap-3 p-0 m-0 list-none sm:grid-cols-2">
      <li v-for="opcao in OPCOES" :key="opcao.chave">
        <button
          type="button"
          :data-onde="opcao.chave"
          class="flex items-center w-full gap-4 p-4 text-start transition min-h-20 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak hover:bg-n-alpha-2 hover:ring-n-slate-7 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          @click="emit('escolheu', opcao.chave)"
        >
          <span
            class="grid shrink-0 place-items-center size-11 rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
            aria-hidden="true"
          >
            <span class="size-6 text-n-slate-12" :class="opcao.icone" />
          </span>
          <span class="flex flex-col min-w-0">
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            <span class="text-base font-semibold text-n-slate-12">{{
              $t(`CONECTAR_EMAIL.ONDE.${opcao.rotulo}`)
            }}</span>
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            <span class="text-sm text-n-slate-11">{{
              $t(`CONECTAR_EMAIL.ONDE.${opcao.rotulo}_TEXTO`)
            }}</span>
          </span>
        </button>
      </li>
    </ul>
    <div>
      <button
        type="button"
        data-voltar-ao-email
        class="inline-flex items-center gap-1.5 px-1 text-base font-semibold rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="ctx.ir('')"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ $t('CONECTAR_EMAIL.ONDE.VOLTAR') }}
      </button>
    </div>
  </section>
</template>
