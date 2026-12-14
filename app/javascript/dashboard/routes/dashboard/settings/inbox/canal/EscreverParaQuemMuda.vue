<script setup>
// #3669 — o pedido pronto, por e-mail, a quem muda o canal: quem só vê toca e escreve. É um link, e não um botão, para
// continuar funcionando dentro do fieldset travado das partes.
// #3850: o mesmo link no aviso de quem só vê e no cartão do problema, logo abaixo de "fale com X".
defineProps({
  // { nome, endereco }: o primeiro nome do administrador e o mailto com assunto e texto prontos.
  pedido: { type: Object, required: true },
});
</script>

<template>
  <a
    :href="pedido.endereco"
    class="inline-flex items-center self-start gap-1 -my-2 text-base font-semibold underline min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
    data-pedir-ao-admin
  >
    <span class="i-lucide-mail size-4" aria-hidden="true" />
    {{
      $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.ESCREVER', { nome: pedido.nome })
    }}
  </a>
</template>
