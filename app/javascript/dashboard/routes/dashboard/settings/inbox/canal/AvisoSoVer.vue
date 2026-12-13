<script setup>
// #3669 — quem só pode ver o canal (inbox_view sem inbox_manage) lê isso no alto de cada parte, com o nome de quem muda.
// Até o servidor deixar quem só vê conectar de novo o mesmo número (#3686) e avisar quem resolve (#3688), o nome é o
// caminho: a pessoa sabe a quem pedir.
defineProps({
  // "Ana Souza ou Bruno Lima"; vazio quando a lista da equipe não chegou.
  quemMuda: { type: String, default: '' },
  // O pedido pronto por e-mail ao primeiro administrador: { nome, endereco }. Sem e-mail na lista, fica só o nome.
  pedido: { type: Object, default: null },
  // #3776: o cartão do problema, no topo, já diz a quem pedir: aqui fica só a frase e o "Escrever para".
  semQuem: { type: Boolean, default: false },
});
</script>

<template>
  <div
    class="flex items-start gap-3 px-4 py-3 m-0 text-sm rounded-xl bg-n-alpha-1 text-n-slate-11 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-aviso-so-ver
  >
    <span
      class="i-lucide-lock size-4 shrink-0 mt-0.5 text-n-slate-11"
      aria-hidden="true"
    />
    <div class="flex flex-col gap-1 min-w-0">
      <p class="m-0">
        <strong class="font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.TITULO') }}
        </strong>
        <template v-if="!semQuem">
          {{
            quemMuda
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.QUEM', {
                  nomes: quemMuda,
                })
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.QUEM_SEM_NOME')
          }}
        </template>
      </p>
      <a
        v-if="pedido"
        :href="pedido.endereco"
        class="inline-flex items-center self-start gap-1 -my-2 font-medium underline min-h-11 text-n-blue-11 underline-offset-2 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        data-pedir-ao-admin
      >
        <span class="i-lucide-mail size-4" aria-hidden="true" />
        {{
          $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.ESCREVER', {
            nome: pedido.nome,
          })
        }}
      </a>
    </div>
  </div>
</template>
