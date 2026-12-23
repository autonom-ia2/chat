<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import TituloDaCena from './TituloDaCena.vue';
import { useTextoDoHorario } from './useTextoDoHorario';

// O que já está pronto. Tocar numa linha volta à cena dela.
const props = defineProps({
  montado: { type: Object, required: true },
  ensaiou: { type: Boolean, default: false },
});

const emit = defineEmits(['rever', 'conectar']);

const { t } = useI18n();
const { diasAbertos } = useTextoDoHorario();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.MONTADO.${chave}`, dados || {});

const linhas = computed(() => {
  const { funil, horario, etiquetas, agente } = props.montado;
  return [
    funil && {
      cena: 'funil',
      nome: texto('FUNIL'),
      detalhe: texto('ETAPAS', { n: funil.etapas.length }),
    },
    horario && {
      cena: 'loja',
      nome: t('ONBOARDING_TRAIL.COM_GUIA.LOJA.HORARIO'),
      detalhe: diasAbertos(horario.dias),
    },
    etiquetas.length && {
      cena: 'loja',
      nome: t('ONBOARDING_TRAIL.COM_GUIA.LOJA.ETIQUETAS'),
      detalhe: texto('ETIQUETAS_TEXTO'),
    },
    agente && {
      cena: 'agente',
      nome: agente.nome,
      detalhe: texto(props.ensaiou ? 'ENSAIOU' : 'PRONTO'),
    },
  ].filter(Boolean);
});
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('TITULO') }}</TituloDaCena>
    <ul
      class="m-0 mt-6 list-none divide-y divide-n-weak dark:divide-n-strong rounded-2xl border border-n-weak bg-n-solid-1 p-1 dark:border-n-strong dark:bg-n-solid-2 shadow-sm md:mt-8 md:p-2 md:baixa:mt-4 max-md:baixa:mt-4"
    >
      <li v-for="linha in linhas" :key="linha.nome">
        <button
          type="button"
          class="flex min-h-12 w-full items-center gap-2 rounded-lg px-3 py-1 text-start text-base text-n-slate-12 hover:bg-n-blue-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand md:min-h-14 md:px-4 md:py-2"
          @click="emit('rever', linha.cena)"
        >
          <span
            class="i-lucide-circle-check size-5 shrink-0 text-n-teal-9"
            aria-hidden="true"
          />
          <b class="shrink-0 font-semibold">{{ linha.nome }}</b>
          <span
            class="min-w-0 flex-1 truncate text-[0.9375rem] text-n-slate-11"
          >
            {{ linha.detalhe }}
          </span>
          <span
            class="i-lucide-chevron-right size-5 shrink-0 text-n-slate-11 rtl:rotate-180"
            aria-hidden="true"
          />
        </button>
      </li>
    </ul>
    <!-- No celular este botão fica no painel do Guia, perto do polegar. -->
    <Button
      lg
      icon="i-lucide-arrow-right"
      trailing-icon
      class="mt-6 !hidden !rounded-xl font-semibold md:!inline-flex"
      :label="texto('CONECTAR')"
      @click="emit('conectar')"
    />
  </div>
</template>
