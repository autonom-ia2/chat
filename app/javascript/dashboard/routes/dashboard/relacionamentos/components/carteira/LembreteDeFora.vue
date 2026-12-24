<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

// #4126 — o rodapé da conferência: a pergunta do lembrete e as duas respostas,
// uma embaixo da outra, sempre à vista. A resposta já guarda o seguro. O erro
// entra no lugar da frase de apoio. A leitura que se perdeu e não deu para
// refazer por dentro troca a pergunta, já respondida, por "Ler de novo e
// guardar".
const props = defineProps({
  // O primeiro nome de quem é o seguro.
  nome: { type: String, default: '' },
  // A chave do catálogo da frase de erro; vazia quando não há erro.
  erro: { type: String, default: '' },
  // A resposta que está sendo guardada: true, false ou null (nenhuma).
  guardando: { type: Boolean, default: null },
  relendo: { type: Boolean, default: false },
  precisaLer: { type: Boolean, default: false },
  ultimaResposta: { type: Boolean, default: null },
});
const emit = defineEmits(['responder', 'lerDeNovo']);

const { t } = useI18n();
const td = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.DE_FORA.${chave}`, valores);
const titulo = computed(() => {
  if (props.precisaLer) return td('PRECISO_LER_DE_NOVO');
  return props.nome ? td('QUER', { nome: props.nome }) : td('QUER_SEM_NOME');
});
const apoio = computed(() => {
  if (props.relendo) return td('RELENDO');
  if (!props.precisaLer) return td('QUER_APOIO');
  return td(props.ultimaResposta ? 'DEPOIS_COM_LEMBRETE' : 'DEPOIS_SEM');
});
const responder = quer => {
  if (props.guardando === null) emit('responder', quer);
};
const lerDeNovo = () => {
  if (props.guardando === null) emit('lerDeNovo');
};
</script>

<template>
  <section
    data-carteira="de-fora-quer"
    class="flex flex-col w-full gap-3"
    :aria-label="titulo"
  >
    <div
      class="flex flex-col gap-2"
      :role="precisaLer || relendo ? 'status' : undefined"
    >
      <h3 class="m-0 text-lg font-semibold leading-6 text-n-slate-12">
        {{ titulo }}
      </h3>
      <p
        v-if="erro"
        role="alert"
        data-carteira="de-fora-erro"
        class="m-0 text-base font-medium text-n-ruby-11"
      >
        {{ t(erro) }}
      </p>
      <p v-else class="m-0 text-sm text-n-slate-11">{{ apoio }}</p>
    </div>
    <Button
      v-if="precisaLer"
      size="lg"
      class="w-full"
      data-carteira="de-fora-reler"
      :label="td('LER_E_GUARDAR')"
      :is-loading="guardando !== null"
      @click="lerDeNovo"
    />
    <div v-else class="flex flex-col gap-3">
      <Button
        size="lg"
        class="w-full"
        data-carteira="guardar-com-lembrete"
        :label="td('SIM')"
        :is-loading="guardando === true"
        :disabled="guardando === false"
        @click="responder(true)"
      />
      <Button
        outline
        size="lg"
        class="w-full -outline-offset-1"
        data-carteira="guardar-sem-lembrete"
        :label="td('NAO')"
        :is-loading="guardando === false"
        :disabled="guardando === true"
        @click="responder(false)"
      />
    </div>
  </section>
</template>
