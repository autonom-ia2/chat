<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import { semPontoSolto } from '../../../carteira/semPontoSolto';

// #4148 — um cliente da carteira em "Quem é este cliente?": o nome, o
// seguro e o final do CPF dele, para ninguém confirmar a pessoa errada. O que fica à direita (a marca da escolha, "Trocar") é de quem usa.
const props = defineProps({
  // { nome, foto, seguro, empresa, finalDoDocumento, soDaConversa }
  cliente: { type: Object, required: true },
});

const { t } = useI18n();
// O CPF que só ele disse, na conversa, não prova que esta é a ficha dele: quem o
// mostra é o alto da lista.
const chaveDoFinal = computed(() => {
  if (props.cliente.soDaConversa) return 'SEM_CPF';
  return props.cliente.empresa ? 'FINAL_DO_CNPJ' : 'FINAL_DO_CPF';
});
</script>

<template>
  <span class="flex items-center flex-1 min-w-0 gap-3">
    <Avatar
      :name="cliente.nome"
      :src="cliente.foto"
      :size="40"
      rounded-full
      class="shrink-0"
    />
    <span class="flex flex-col flex-1 min-w-0 gap-1">
      <span class="text-base font-medium leading-6 break-words text-n-slate-12">
        {{ cliente.nome }}
      </span>
      <span class="text-sm leading-5 break-words text-pretty text-n-slate-11">
        {{ semPontoSolto(cliente.seguro) }}
      </span>
      <span
        v-if="cliente.finalDoDocumento"
        data-final-do-documento
        class="text-sm leading-5 text-pretty tabular-nums text-n-slate-11"
      >
        {{
          t(`SEGURO_COM_A_EQUIPE.ESCOLHER.${chaveDoFinal}`, {
            final: cliente.finalDoDocumento,
          })
        }}
      </span>
    </span>
    <slot />
  </span>
</template>
