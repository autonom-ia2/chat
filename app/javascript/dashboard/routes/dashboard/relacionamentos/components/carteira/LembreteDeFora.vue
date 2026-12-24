<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

// #4126 — o rodapé da conferência: a pergunta do lembrete e as duas respostas,
// uma embaixo da outra, sempre à vista. A resposta já guarda o seguro.
const props = defineProps({
  // O primeiro nome de quem é o seguro.
  nome: { type: String, default: '' },
  // A chave do catálogo da frase de erro; vazia quando não há erro.
  erro: { type: String, default: '' },
  // A resposta que está sendo guardada: true, false ou null (nenhuma).
  guardando: { type: Boolean, default: null },
});
const emit = defineEmits(['responder']);

const { t } = useI18n();
const td = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.DE_FORA.${chave}`, valores);
const responder = quer => {
  if (props.guardando === null) emit('responder', quer);
};
</script>

<template>
  <section
    data-carteira="de-fora-quer"
    class="flex flex-col w-full gap-3"
    :aria-label="nome ? td('QUER', { nome }) : td('QUER_SEM_NOME')"
  >
    <p
      v-if="erro"
      role="alert"
      data-carteira="de-fora-erro"
      class="m-0 text-base font-medium text-n-ruby-11"
    >
      {{ t(erro) }}
    </p>
    <div class="flex flex-col gap-0.5">
      <h3 class="m-0 text-lg font-semibold leading-6 text-n-slate-12">
        {{ nome ? td('QUER', { nome }) : td('QUER_SEM_NOME') }}
      </h3>
      <p class="m-0 text-sm text-n-slate-11">{{ td('QUER_APOIO') }}</p>
    </div>
    <div class="flex flex-col gap-2">
      <Button
        size="lg"
        class="w-full"
        data-carteira="guardar-com-lembrete"
        :label="td('SIM')"
        :is-loading="guardando === true"
        @click="responder(true)"
      />
      <Button
        outline
        size="lg"
        class="w-full"
        data-carteira="guardar-sem-lembrete"
        :label="td('NAO')"
        :is-loading="guardando === false"
        @click="responder(false)"
      />
    </div>
  </section>
</template>
