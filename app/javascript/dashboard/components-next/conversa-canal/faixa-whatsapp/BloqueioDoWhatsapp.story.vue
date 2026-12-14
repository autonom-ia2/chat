<script setup>
// #3419 — o número da caixa bloqueado pelo WhatsApp: as telas para aprovação, com o painel real e dados inventados.
// Tudo entra por import dinâmico: o Histoire lê a história no Node, e o painel inteiro só abre no navegador.
const VARIANTES = [
  {
    id: 'faixa-bloqueada',
    titulo: '1. Faixa na lista: bloqueado por um tempo',
  },
  { id: 'com-prazo', titulo: '2. Conexão: bloqueado até hoje à tarde' },
  { id: 'confirmar-outro', titulo: '3. Conectar outro número: confirmar' },
  { id: 'qr-outro', titulo: '4. QR Code para o outro número' },
  { id: 'outro-conectou', titulo: '5. Outro número conectado: pronto' },
  { id: 'voltou', titulo: '6. O bloqueio acabou: pronto' },
  { id: 'sem-prazo', titulo: '7. Bloqueado sem prazo' },
  { id: 'prazo-vencido', titulo: '8. Prazo passou e o WhatsApp não liberou' },
  { id: 'membro', titulo: '9. Membro da caixa: a quem pedir' },
  { id: 'faixa-nosso-lado', titulo: '10. Faixa na lista: problema nosso' },
  { id: 'nosso-lado', titulo: '11. Conexão: problema nosso' },
  {
    id: 'desistiu',
    titulo: '12. Desistiu do outro número, com prazo',
  },
  {
    id: 'desistiu-sem-prazo',
    titulo: '13. Desistiu do outro número, sem prazo: conectar o antigo',
  },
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
    title="Components/Conversation/BloqueioDoWhatsapp"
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
      <TelaDoPainel />
    </Variant>
  </Story>
</template>
