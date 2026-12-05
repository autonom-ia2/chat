<script setup>
// #3326 — "Trazer conversas" na aba Conexão: as telas para aprovação, com o painel real e dados inventados.
// Tudo entra por import dinâmico: o Histoire lê a história no Node, e o painel inteiro só abre no navegador.
const VARIANTES = [
  { id: 'convite', titulo: 'Acabou de reconectar' },
  { id: 'depois', titulo: 'Conectada, aberta depois' },
  { id: 'sem-queda', titulo: 'Conectada, sem queda registrada' },
  { id: 'sem-grupos', titulo: 'Caixa que não recebe grupos' },
  { id: 'fila', titulo: 'Esperando começar' },
  { id: 'trazendo', titulo: 'Trazendo' },
  { id: 'pronta', titulo: 'Pronto' },
  { id: 'nada', titulo: 'Nada novo no período' },
  { id: 'falhou', titulo: 'Falhou' },
  { id: 'parou', titulo: 'Parou no meio' },
  { id: 'caiu-de-novo', titulo: 'Caiu de novo depois de trazer' },
  { id: 'so-falhas', titulo: 'Terminou só com falhas' },
  { id: 'nao-continuou', titulo: 'Não conseguiu continuar' },
  { id: 'nao-aceitou', titulo: 'O pedido não foi aceito' },
  { id: 'desconectada', titulo: 'Caixa desconectada' },
  { id: 'sem-funcao', titulo: 'Motor sem a função' },
];

const prepararApp =
  id =>
  async ({ app }) => {
    const { instalarPainel } = await import('./historia/instalarPainel');
    await instalarPainel(app, id);
  };
</script>

<template>
  <Story
    title="Components/Conversation/TrazerConversas"
    :layout="{ type: 'single', iframe: true }"
  >
    <Variant
      v-for="variante in VARIANTES"
      :id="variante.id"
      :key="variante.id"
      :title="variante.titulo"
      :setup-app="prepararApp(variante.id)"
    >
      <!-- Componente global, registrado em instalarPainel. -->
      <!-- eslint-disable-next-line vue/no-undef-components -->
      <TelaDeTrazer />
    </Variant>
  </Story>
</template>
