<script setup>
import { ref } from 'vue';
import FichaDaImagem from './FichaDaImagem.vue';
import JanelaDeMarcar from './JanelaDeMarcar.vue';

// Tela inventada, desenhada aqui para a história não carregar arquivo.
const telaInventada = (largura, altura) => {
  const tela = document.createElement('canvas');
  tela.width = largura;
  tela.height = altura;
  const contexto = tela.getContext('2d');
  contexto.fillStyle = '#f3f5f8';
  contexto.fillRect(0, 0, largura, altura);
  contexto.fillStyle = '#17324d';
  contexto.fillRect(0, 0, largura, 80);
  contexto.fillStyle = '#ffffff';
  for (let y = 120; y < altura - 100; y += 140) {
    contexto.fillRect(40, y, largura - 80, 100);
  }
  return tela.toDataURL('image/png');
};

const esperar = () =>
  new Promise(resolve => {
    setTimeout(resolve, 800);
  });
const falhar = async () => {
  await esperar();
  throw new Error('story');
};

const variantes = [
  { titulo: 'Screenshot', src: telaInventada(1600, 1000), aoSalvar: esperar },
  { titulo: 'Very tall', src: telaInventada(780, 2400), aoSalvar: esperar },
  { titulo: 'Very wide', src: telaInventada(2400, 450), aoSalvar: esperar },
  { titulo: 'Save fails', src: telaInventada(1600, 1000), aoSalvar: falhar },
  { titulo: 'Cannot open', src: 'data:image/png;base64,', aoSalvar: esperar },
];
const aberta = ref(null);
</script>

<template>
  <Story
    title="Components/Conversation/MarcarImagem"
    :layout="{ type: 'grid', width: '400px' }"
  >
    <Variant
      v-for="variante in variantes"
      :key="variante.titulo"
      :title="variante.titulo"
    >
      <div class="p-4 bg-n-background">
        <FichaDaImagem
          nome="image.png"
          :tamanho="93184"
          :miniatura="variante.src"
          @marcar="aberta = variante"
        />
        <JanelaDeMarcar
          v-if="aberta === variante"
          nome="image.png"
          tipo="image/png"
          :src="variante.src"
          :ao-salvar="variante.aoSalvar"
          @fechar="aberta = null"
        />
      </div>
    </Variant>
  </Story>
</template>
