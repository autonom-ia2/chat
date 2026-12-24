<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

// #4126 — o rodapé da conferência: a pergunta do lembrete e as duas respostas,
// uma embaixo da outra, sempre à vista. A resposta já guarda o seguro. O erro
// entra no lugar da frase de apoio. A leitura que se perdeu e não deu para
// refazer por dentro troca as respostas por "Ler de novo".
const props = defineProps({
  // O primeiro nome de quem é o seguro.
  nome: { type: String, default: '' },
  // A chave do catálogo da frase de erro; vazia quando não há erro.
  erro: { type: String, default: '' },
  // A resposta que está sendo guardada: true, false ou null (nenhuma).
  guardando: { type: Boolean, default: null },
  relendo: { type: Boolean, default: false },
  precisaLer: { type: Boolean, default: false },
});
const emit = defineEmits(['responder', 'lerDeNovo']);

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
    <div class="flex flex-col gap-2">
      <h3 class="m-0 text-lg font-semibold leading-6 text-n-slate-12">
        {{ nome ? td('QUER', { nome }) : td('QUER_SEM_NOME') }}
      </h3>
      <p
        v-if="erro"
        role="alert"
        data-carteira="de-fora-erro"
        class="m-0 text-base font-medium text-n-ruby-11"
      >
        {{ t(erro) }}
      </p>
      <p
        v-else
        :role="relendo ? 'status' : undefined"
        class="m-0 text-sm text-n-slate-11"
      >
        {{ td(relendo ? 'LENDO' : 'QUER_APOIO') }}
      </p>
    </div>
    <Button
      v-if="precisaLer && !relendo"
      size="lg"
      class="w-full"
      data-carteira="de-fora-reler"
      :label="td('LER_DE_NOVO')"
      :is-loading="guardando !== null"
      @click="emit('lerDeNovo')"
    />
    <div v-else class="flex flex-col gap-3">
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
        class="w-full -outline-offset-1"
        data-carteira="guardar-sem-lembrete"
        :label="td('NAO')"
        :is-loading="guardando === false"
        @click="responder(false)"
      />
    </div>
  </section>
</template>
