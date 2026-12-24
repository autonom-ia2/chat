<script setup>
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import { semPontoSolto } from '../../../carteira/semPontoSolto';

// #4148 — um cliente da carteira em "Quem é este cliente?": o nome, o
// seguro e o final do CPF dele, para ninguém confirmar a pessoa errada. O que fica à direita (a marca da escolha, "Trocar") é de quem usa.
defineProps({
  // { nome, foto, seguro, empresa, finalDoDocumento }
  cliente: { type: Object, required: true },
});

const { t } = useI18n();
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
        class="text-sm leading-5 tabular-nums text-n-slate-11"
      >
        {{
          t(
            `SEGURO_COM_A_EQUIPE.ESCOLHER.${cliente.empresa ? 'FINAL_DO_CNPJ' : 'FINAL_DO_CPF'}`,
            { final: cliente.finalDoDocumento }
          )
        }}
      </span>
    </span>
    <slot />
  </span>
</template>
