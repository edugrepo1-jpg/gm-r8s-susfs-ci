# SuSFS 2.3 no Galaxy S20 FE Exynos

Este workflow compila um candidato para o SM-G780F (`r8s`) a partir de um commit fixo do GmKernel e da revisão legacy do KernelSU-Next. A execução depende do patch fornecido pelo proprietário. As verificações do GmKernel cobrem a política do ChargeMaxV3 e os ganchos do ColorOS 17. O workflow também verifica a configuração do SuSFS e os símbolos na imagem.

O log, os patches e os componentes gerados ficam em um artefato GPG criptografado para uso pessoal. `R8S_SUSFS_OVERLAY_1` e `R8S_SUSFS_OVERLAY_2` contêm, em ordem, as duas partes do `tar.xz` em Base64 com `kernel.patch`, `ksu.patch` e `SUSFS-LICENSE`. `R8S_ARTIFACT_KEY` contém a chave do artefato. A entrada `overlay_sha256` identifica a versão exata do `tar.xz` usada na execução.

`Image`, `dtb.img` e `dtbo.img` são componentes para reempacotamento com o ramdisk da ROM. A validação de inicialização, root e SuSFS ocorre no r8s após o teste com a imagem reempacotada.
