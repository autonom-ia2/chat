<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';
import TituloDaCena from '../TituloDaCena.vue';
import AcaoDaCena from '../conectar/AcaoDaCena.vue';
import EsperaDaCena from '../conectar/EsperaDaCena.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';

// Sem outro celular por perto: alguém manda o "oi" pelo link pronto.
const props = defineProps({
  link: { type: String, required: true },
  // O que já vai escrito.
  mensagem: { type: String, required: true },
  noCelular: { type: Boolean, default: false },
  // Chegou outra mensagem: o caminho dela vem no lugar de copiar.
  soEnviar: { type: Boolean, default: false },
});
const emit = defineEmits(['voltar', 'copiou']);

const { t } = useI18n();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.RESPOSTA.PEDIR.${chave}`, dados || {});

const copiado = ref(false);
const podeEnviar = props.noCelular && typeof navigator.share === 'function';

// O navegador não deixou copiar: o endereço aparece, para ela copiar à mão.
const naoCopiou = ref(false);
const copiar = async () => {
  try {
    await copyTextToClipboard(texto('CONVITE', { link: props.link }));
    copiado.value = true;
    emit('copiou');
  } catch {
    naoCopiou.value = true;
  }
};
const enviar = async () => {
  try {
    await navigator.share({ text: texto('CONVITE', { link: props.link }) });
  } catch (erro) {
    // Fechou a janela de enviar: continua aqui. Se ela não abriu, copia.
    if (erro?.name !== 'AbortError') copiar();
  }
};
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('TITULO') }}</TituloDaCena>
    <p class="mb-0 mt-2 max-w-[38rem] text-base text-n-slate-11">
      {{ texto(podeEnviar ? 'TEXTO_ENVIAR' : 'TEXTO_COPIAR') }}
    </p>
    <p
      class="mb-0 mt-6 w-fit max-w-full break-words rounded-2xl rounded-es bg-n-slate-3 px-4 py-3 text-base text-n-slate-12 max-md:baixa:mt-4"
      :class="{ 'select-all break-all': naoCopiou }"
      data-mensagem
    >
      {{ naoCopiou ? link : mensagem }}
    </p>
    <EsperaDaCena class="mt-4" :texto="texto('ESPERA')" />
    <AcaoDaCena>
      <Button
        lg
        class="!rounded-xl font-semibold"
        :icon="
          podeEnviar
            ? 'i-lucide-send'
            : copiado
              ? 'i-lucide-check'
              : 'i-lucide-copy'
        "
        :label="texto(podeEnviar ? 'ENVIAR' : copiado ? 'COPIADO' : 'COPIAR')"
        @click="podeEnviar ? enviar() : copiar()"
      />
    </AcaoDaCena>
    <LinkDaCena
      v-if="podeEnviar && !soEnviar"
      class="mt-3"
      :rotulo="texto(copiado ? 'COPIADO' : 'COPIAR')"
      @click="copiar"
    />
    <LinkDaCena
      v-if="!noCelular"
      class="mt-3"
      :rotulo="texto('VOLTAR')"
      @click="emit('voltar')"
    />
  </div>
</template>
