<script setup>
// #3791 — onde o dono tem um botão de mudar (conectar, conectar de novo), quem só vê lê a quem pedir, pelo nome, e logo
// abaixo o caminho: o "Escrever para…" com o e-mail pronto ao administrador (o mesmo do aviso do cabeçalho da parte).
// Sem administrador com e-mail na lista, o pedido de ajuda à equipe da plataforma, para ninguém ficar sem ter onde tocar.
import PedirAjudaAEquipe from '../../../canais/conectar/PedirAjudaAEquipe.vue';
import { useQuemMudaOCanal, usePedidoAoAdmin } from './soPodeVerOCanal';

defineProps({
  // a chave em CANAL_24H.SO_VER, com o {nomes}
  chave: { type: String, required: true },
  caixa: { type: Object, default: null },
  // onde estão o assunto e o motivo do pedido de ajuda (CANAL_24H.AJUDA ou CANAL_LIGACOES.AJUDA)
  ajuda: { type: String, default: 'CANAL_24H.AJUDA' },
});
const nomes = useQuemMudaOCanal();
const pedido = usePedidoAoAdmin();
</script>

<template>
  <div class="flex flex-col gap-1">
    <p
      data-peca-a-quem-muda
      class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
    >
      <span
        class="i-lucide-lock size-4 shrink-0 mt-0.5 text-n-slate-11"
        aria-hidden="true"
      />
      <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
      {{ $t(`CANAL_24H.SO_VER.${chave}`, { nomes }) }}
    </p>
    <a
      v-if="pedido"
      :href="pedido.endereco"
      data-peca-escrever
      class="inline-flex items-center self-start gap-1 -my-1 text-sm font-medium underline ltr:ml-6 rtl:mr-6 min-h-11 text-n-blue-11 underline-offset-2 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
    >
      <span class="i-lucide-mail size-4" aria-hidden="true" />
      {{
        $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.ESCREVER', { nome: pedido.nome })
      }}
    </a>
    <div v-else class="ltr:ml-6 rtl:mr-6" data-peca-pedir-ajuda>
      <PedirAjudaAEquipe
        motivo="SO_VER"
        :prefixo="ajuda"
        :caixa="caixa"
        oficial
        discreto
      />
    </div>
  </div>
</template>
