<script setup>
// #3793 — a chave do Google ou da Microsoft salva na conta e nunca usada (gc, mc). Primeiro o resumo (salva em tal dia,
// nenhum e-mail entrou com ela) e a tentativa: se o provedor barrar, a volta do login mostra o conserto. Depois, quem
// prefere começar do zero cria a chave pelo guia. O que conferir no console fica recolhido, para quem cuida da chave.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import BotaoDeEntrar from './BotaoDeEntrar.vue';
import ListaDoPasso from './ListaDoPasso.vue';
import PassoDoGuia from './PassoDoGuia.vue';
import { useContextoDoEmail } from './contexto';
import { dataDaChave } from './emailDaJornada';

const props = defineProps({
  rotulo: { type: String, required: true },
  // O que conferir no console do provedor: [{ texto, link?, copiar? }].
  itens: { type: Array, required: true },
});

const { t, locale } = useI18n();
const ctx = useContextoDoEmail();
const microsoft = computed(() => ctx.provedor.value === 'microsoft');
const titulo = computed(() =>
  microsoft.value
    ? t('CONECTAR_EMAIL.CONFERIR.TITULO_PASSO_MICROSOFT')
    : t('CONECTAR_EMAIL.CONFERIR.TITULO_PASSO_GOOGLE')
);
const seBarrar = computed(() =>
  microsoft.value
    ? t('CONECTAR_EMAIL.CONFERIR.SE_BARRAR_MICROSOFT')
    : t('CONECTAR_EMAIL.CONFERIR.SE_BARRAR_GOOGLE')
);
const noConsole = computed(() =>
  microsoft.value
    ? t('CONECTAR_EMAIL.CONFERIR.NO_CONSOLE_MICROSOFT')
    : t('CONECTAR_EMAIL.CONFERIR.NO_CONSOLE_GOOGLE')
);
const data = computed(() => dataDaChave(ctx.chave.value.salvaEm, locale.value));
const texto = computed(() =>
  data.value
    ? t('CONECTAR_EMAIL.CONFERIR.SALVA_EM', { data: data.value })
    : t('CONECTAR_EMAIL.CONFERIR.SALVA')
);
const criar = computed(() =>
  !microsoft.value && ctx.gmailPessoal.value
    ? t('CONECTAR_EMAIL.CONFERIR.CRIAR_PESSOAL')
    : t('CONECTAR_EMAIL.CONFERIR.CRIAR')
);
</script>

<template>
  <PassoDoGuia
    :rotulo="props.rotulo"
    :titulo="titulo"
    :texto="texto"
    :email="ctx.email.value"
    motivo-da-ajuda="CHAVE"
  >
    <div data-conferir class="flex flex-col gap-3">
      <BotaoDeEntrar :rotulo="$t('CONECTAR_EMAIL.CONFERIR.TENTAR')" />
      <p
        class="flex items-start gap-2 m-0 text-base leading-relaxed text-n-slate-11"
      >
        <span
          class="i-lucide-shield-check size-4 shrink-0 mt-1"
          aria-hidden="true"
        />
        {{ seBarrar }}
      </p>
    </div>
    <div class="flex flex-col gap-3 p-4 rounded-2xl bg-n-alpha-1">
      <div class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ $t('CONECTAR_EMAIL.CONFERIR.DO_ZERO') }}
        </p>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CONECTAR_EMAIL.CONFERIR.DO_ZERO_TEXTO') }}
        </p>
      </div>
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-criar-chave
          secundario
          seta
          icone="i-lucide-key-round"
          :rotulo="criar"
          @click="ctx.ir(microsoft ? 'm0' : 'g0')"
        />
      </div>
    </div>
    <details
      data-conferir-no-console
      class="group rounded-2xl ring-1 ring-inset ring-n-weak"
    >
      <summary
        class="flex items-center justify-between gap-3 px-4 text-base font-semibold list-none cursor-pointer min-h-12 rounded-2xl text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
      >
        {{ noConsole }}
        <span
          class="i-lucide-chevron-down size-5 shrink-0 transition group-open:rotate-180"
          aria-hidden="true"
        />
      </summary>
      <div class="px-4 pt-2 pb-4">
        <ListaDoPasso :itens="itens" />
      </div>
    </details>
  </PassoDoGuia>
</template>
