<script setup>
// #3669 — quem só pode ver o canal (inbox_view sem inbox_manage) lê isso no alto de cada parte, com o nome de quem muda.
// Até o servidor deixar quem só vê conectar de novo o mesmo número (#3686) e avisar quem resolve (#3688), o nome é o
// caminho: a pessoa sabe a quem pedir.
import EscreverParaQuemMuda from './EscreverParaQuemMuda.vue';

defineProps({
  // "Ana Souza ou Bruno Lima"; vazio quando a lista da equipe não chegou.
  quemMuda: { type: String, default: '' },
  // O pedido pronto por e-mail ao primeiro administrador: { nome, endereco }. Sem e-mail na lista, fica só o nome.
  pedido: { type: Object, default: null },
  // #3776: o cartão do problema, no topo, já diz a quem pedir. #3850: e traz o "Escrever para" logo abaixo; aqui fica
  // só a frase, e o nome aparece uma vez só.
  semQuem: { type: Boolean, default: false },
  // #4012: a parte em que quem só vê também usa alguma coisa diz qual, no lugar do texto de sempre.
  texto: { type: String, default: '' },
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
        <!-- O espaço depois do ponto: a quebra de linha entre </strong> e o texto some ao compilar (#3850). -->
        <template v-if="!semQuem">
          {{
            ` ${
              texto ||
              (quemMuda
                ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.QUEM', {
                    nomes: quemMuda,
                  })
                : $t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.QUEM_SEM_NOME'))
            }`
          }}
        </template>
      </p>
      <EscreverParaQuemMuda v-if="pedido && !semQuem" :pedido="pedido" />
    </div>
  </div>
</template>
