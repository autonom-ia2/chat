<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// #3474 — um filtro de anúncio ou de etiqueta com um valor que a conta não tem
// nunca casa: a automação ficaria ligada sem rodar. Diz qual filtro, e o que
// escolher no lugar (ou, se a conta ainda não tem nada para escolher, quando a
// lista aparece). Não impede de salvar: o nome pode chegar depois.
const props = defineProps({
  // [{ tipo, valor, opcoes, total }], do servidor (ValorSemCorrespondencia).
  avisos: { type: Array, required: true },
});

const { t } = useI18n();
const P = 'AUTOMACAO_LIVRE.SEM_CORRESPONDENCIA';
// A frase de cada tipo, com a variante de quando a conta ainda não tem nada
// para escolher.
const CHAVE = {
  anuncio: { com: 'ANUNCIO', sem: 'ANUNCIO_NENHUM' },
  etiqueta_da_conversa: { com: 'ETIQUETA', sem: 'ETIQUETA_NENHUMA' },
  etiqueta_do_contato: { com: 'ETIQUETA', sem: 'ETIQUETA_NENHUMA' },
};

const opcoesEmTexto = ({ opcoes, total }) =>
  [
    opcoes.join(', '),
    total > opcoes.length ? t(`${P}.MAIS`, { n: total - opcoes.length }) : '',
  ]
    .filter(Boolean)
    .join(' ');

const linhas = computed(() =>
  props.avisos.map(aviso => {
    const { com, sem } = CHAVE[aviso.tipo];
    const nome = `${P}.${aviso.opcoes.length ? com : sem}`;
    return {
      id: `${aviso.tipo}:${aviso.valor}`,
      texto: t(nome, { valor: aviso.valor, opcoes: opcoesEmTexto(aviso) }),
    };
  })
);
</script>

<template>
  <div
    data-aviso-de-valor
    role="status"
    class="flex flex-col gap-2 p-4 text-[0.9375rem] rounded-2xl bg-n-amber-3 text-n-amber-12"
  >
    <p class="flex items-center gap-2 mb-0 font-semibold">
      <span class="i-lucide-filter-x size-5 shrink-0" aria-hidden="true" />
      {{ $t(`${P}.TITULO`, avisos.length) }}
    </p>
    <p v-for="linha in linhas" :key="linha.id" class="mb-0">
      {{ linha.texto }}
    </p>
  </div>
</template>
