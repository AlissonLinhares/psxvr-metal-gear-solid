# VR: lentes físicas (binóculo, PSG1, Stinger, câmera) — TODO desta tarefa

TODO exclusivo desta tarefa. Não misturar com `docs/VR_TODO.md` nem com outras tarefas.
Escrito para que outro agente possa continuar sem contexto. Atualizado em 2026-11-24.

Legenda: `[ ]` a fazer, `[~]` em andamento, `[x]` feito. **[lido]** = conferido no código,
**[deduzido]** = hipótese, confirmar antes de usar. "Feito" significa compilado e com testes
automáticos; o que o usuário aprovou no headset é marcado **(testado)**.

## Objetivo

- **Binóculo e câmera:** a imagem ampliada aparece na própria lente do objeto. Sem tela de cinema.
- **PSG1:** a imagem no zoom máximo aparece na lente da luneta. **Ignorar a implementação original**:
  não deitar, não forçar 1ª pessoa, sem tremor. A bala segue a arma.
- **Diazepam:** enquanto durar (`GM_TranquilizerTimer > 0`), o movimento da mão na PSG1 fica
  2 vezes mais lento.
- **Stinger:** sem luneta; só o bipe de travamento. Trava e míssil seguem o tubo.
- **Display (pedido em 25/11):** câmera com display traseiro, foto tirada e salva nele; monitor da
  Nikita com a visão do míssil. O Stinger ficou sem display até
  22/12/2026, quando o usuário pediu uma tela na mira, com um quadrado vermelho no alvo travado.
- Dutos, óculos noturno/térmico, máscara de gás e caixa: fora desta tarefa.

## Regras do usuário

- Nunca fazer commit sem ordem explícita. Commit em nome do usuário, sem citar o Claude, sem push.
- Não alterar as poses de `renderers/godot/project/vr_grips.json`.
- Tudo atrás de uma opção: variável `MGS_VR_LENS=1`, caixa "Physical lenses" no launcher (ligada por padrão desde 21:59 de 24/11).
- Uma etapa por vez; a seguinte espera o teste do usuário no headset.
- Responder em português. Dizer o que foi lido e o que foi deduzido.

## Fatos do código

- **[lido]** `vendor/mgs/source/game/camera.c` `FirstPersonGameplayActive`: com
  `GM_Camera.first_person != 0` retorna 0, a flag `VIEW_GAMEPLAY` cai e `vr_rig.gd` mostra a tela
  de cinema. `FirstPersonApplyHandRequests` e os eventos de pente também deixam de rodar.
- **[lido]** Quem liga `first_person` (`chara/snake/sna_init.c`): item com `GM_ItemTypes & 2` e arma com
  flag `0x200` chamam `sub_8004EB74`; a PSG1 também chama em `sna_anim_psg1_80056DDC`. `sna_8004EC8C`
  liga nos dutos e `bullet/rmissile.c` na Nikita: **não** tratar esses dois como lente.
- **[lido]** `vr_inventory.gd`, `EYE_DEVICES` (itens 1 e 12): equipa com a mão a menos de 16 cm do
  rosto. `update(active=false)` retorna cedo, então na tela de cinema a mão não é processada.
- **[lido]** `equip/scope.c` e `equip/jpegcam.c`: ângulo e zoom vêm do controle do jogo; zoom 320 a
  3200, limitado pela distância até a parede. Círculo aumenta, X diminui.
- **[lido]** `weapon/rifle.c`: retorna antes de atirar se o corpo não está `DG_FLAG_INVISIBLE`; zoom
  máximo 3000 limitado por `GetZoomLimit`. `sna_anim_psg1_helper_80057FD4` recarrega sozinho com
  `GM_Magazine == 0` e conflita com o pente manual; o bloqueio de `sub_80057BF0` só cobre SOCOM e FA-MAS.
- **[lido]** `okajima/wolf/unknown.c`: a luta confere `GM_Camera.zoom` (900) e projeta pela câmera nativa.
- **[lido]** `thing/sgtrect3.c`: trava pela matriz da câmera nativa e toca `SE_STINGER_LOCKON`.
  `weapon/aam.c`: o míssil sai de `GM_SnakeCamera.position` com `root_ctrl->rot`, não do tubo.
- **[lido]** Em VR a câmera nativa segue a cabeça (`FirstPersonApplyVrView`).
- **[lido]** `okajima/bullet.c` `VrAimedWorld`: o tiro só segue a mão com `VIEW_GAMEPLAY` ativo.
- **[lido]** `VrReply` usa os 128 bytes máximos. Reaproveitar `lob_from`/`lob_step` (só granadas) com
  uma nova flag. `VrState` tem 136 bytes; o limite dele não foi conferido.
- **[lido]** `vr_guns.gd`: PSG1 tem `scope_eye`. `vr_laser.gd` é exemplo de SubViewport extra no mesmo mundo.
- **[lido]** Visão noturna/térmica: o compositor está só em `scene_view.camera`, não no headset.
- **[lido]** Foto: `JpegCompressFrame` lê a VRAM (`StoreImage`), o fantasma usa `DG_PointCheckOne`.
  `docs/GODOT_PRESENTATION_COVERAGE.md` diz que a captura da cena Godot não foi implementada.
- **[lido]** `vendor/mgs` é gerado pelos patches: toda mudança nativa precisa ir para
  `patches/mgs-vr-motion.patch` além da árvore de trabalho.

## Etapa 1: base e binóculo **(testado e aprovado pelo usuário)**

Decisão: o binóculo **não equipa o scope nativo**. Tudo fica no Godot, então a tela de cinema nunca
abre e nada do C muda (sem mudança de protocolo nem de `FirstPersonGameplayActive` nesta etapa).

- [x] `MGS_VR_LENS` desligado por padrão; desligado, `lens` é nulo e o caminho antigo não muda.
- [x] `renderers/godot/project/vr_lens.gd`: SubViewport + Camera3D no mesmo mundo, só ligado no olho.
- [x] Discos nas oculares (pontos de `binoculars()` em `items.py`), sem mudar modelo nem pose.
- [x] Zoom em 4 passos (2x, 4x, 7x, 10x = zoom do jogo 640 a 3200): gatilho esquerdo no olho.
- [x] `vr_inventory.gd`: ligar a 16 cm do rosto, desligar a 21 cm, desligar fora do gameplay.
- [x] Caixa no launcher (`VrLens`), no código; o executável só muda ao recompilar com ele fechado.
- [x] `tests/vr_lens_test.gd` (lógica sem janela e imagem com janela).
- [x] Teste do usuário no headset **(testado)**.
- [ ] Limite de zoom por distância da parede (o jogo limita; aqui ainda não).
- [ ] Sniper Wolf olha `GM_Item == IT_Scope`: com o binóculo físico esse brilho do laser não aparece.

## Etapa 2: PSG1 **(testado e aprovado pelo usuário)**

- [x] Com a lente ligada, a PSG1 usa a função, as flags da SOCOM e as animações da FA-MAS
      (`sna_weapon_switching_helper2_800511BC`): em pé, sem 1ª pessoa, sem tremor.
- [x] `weapon/rifle.c`: atira sem corpo invisível e sem a mira plana. Roteiros não a deitam de novo.
- [x] Recarga automática bloqueada; pente manual do `vr_firearm.gd`. Tiro único por puxada do gatilho.
- [x] Lente em `scope_eye`, zoom fixo 3000, liga a 15 cm do olho e desliga a 21 cm. Retículo simples próprio.
- [x] Protocolo: `MGS_VR_LENS` (1024) e `MGS_VR_SCOPED` (2048) na resposta, `MGS_VR_VIEW_CALM` (8) no
      estado. Tamanho das mensagens não mudou.
- [x] No olho, o tiro sai pelo eixo da luneta e a câmera nativa e `GM_Camera.zoom` a acompanham.
- [x] Diazepam: metade da rotação e da posição da mão, só com o olho na luneta; atraso limitado a
      0,2 rad e 3 cm, volta suave em 0,25 s (`_calm_frame`).
- [x] Teste do usuário no headset **(testado)**; Diazepam não foi citado em particular.
- [ ] Sniper Wolf: a luta foi feita para a mira original; nada foi jogado ainda.
- [ ] **[deduzido]** As animações da FA-MAS com a PSG1 devem funcionar (o corpo fica oculto).
- [ ] Zoom fixo não encurta perto de paredes (o original encurta).

## Etapa 3: Stinger **(testado e aprovado pelo usuário)**

- [x] Com a lente ligada, usa flags e função da SOCOM e animações da FA-MAS, como a PSG1: sem tela de cinema.
- [x] Câmera nativa segue o tubo (zoom 320) enquanto o Stinger está equipado; a trava nativa acompanha.
- [x] Míssil sai da boca do tubo na direção dele (`weapon/aam.c`); um disparo por puxada do gatilho.
- [x] Bipe `SE_STINGER_LOCKON` mantido. A mira e o texto nativos só existem na janela plana.
- [x] Teste do usuário no headset **(testado)**; Hind e Rex não foram citados em particular.
- [x] Tela na mira (22/12/2026, `vr_lens.gd` entrada `stinger`): visão do tubo em 2x; quadrado vermelho no alvo de
  `target_800BDF00`, enviado em `VrState.lock` (bytes 672..687). Desligada com o tubo vazio e sem trava. Não testada no headset.
- [ ] **[deduzido]** O míssil pode nascer perto de paredes; o áudio e a janela plana seguem o tubo.

## Etapa 4: câmera com display **(testado e aprovado pelo usuário)**

- [x] **[lido]** `renderer.gd` compõe o mundo Godot no quadro que `StoreImage` lê. **[deduzido]** A foto
      mostra a vista da câmera nativa; nunca vista salva; em widescreen pode sair espremida.
- [x] Display de 7 cm na traseira (`OPTICS[12]`, moldura por código), ligado enquanto a câmera está na mão.
- [x] Gatilho: a câmera nativa vai para a lente por 0,15 s, dispara e volta (`SHOT_DELAY`, `SHOT_HOLD`).
- [x] `MGS_VR_VIEW_PHOTO`: durante a foto e o salvamento, a tela plana aparece no display, não no cinema
      (`photo_screen`, `show_picture`). A confirma, B cancela. Analógico direito vertical = zoom.
- [x] `jpegcam.c` e o item nativo sem 1ª pessoa, mira, texto nem giro.
- [ ] **Teste do usuário no headset**: display, zoom, salvar, voltar ao jogo, foto de fantasma.
- [ ] **[deduzido]** O mundo fica congelado durante o salvamento; a arma da mão direita some nesse tempo.

## Etapa 5: monitor da Nikita **(testado e aprovado pelo usuário)**

- [x] A peça `Monitor` do modelo recebe a imagem (`OPTICS["nikita"]`); dobra junto com ela.
- [x] Vazia: apagado. Carregada: vista da boca do tubo. Em voo: vista do míssil. Após o fim: chiado 1,2 s.
- [x] `bullet/rmissile.c`: sem 1ª pessoa nativa; esquerda/direita do analógico esquerdo gira o míssil
      (`SetMissileDir1P`); bipe de combustível baixo mantido. Publica posição e direção (`MgsVrSetMissile`).
- [x] `camera.c` `MissileFromHands`: a visão continua no Snake em voo, mesmo com câmeras de área do míssil.
- [x] `VrState` foi de 136 para 164 bytes.
- [ ] **Teste do usuário no headset**: monitor, direção, porta/duto, voltar ao normal.
- [ ] **[deduzido]** Áreas longe do Snake podem não estar desenhadas na vista do míssil.

## Fim

- [x] Caixa no launcher (código em `launcher/Settings.cs`, `Launcher.cs`, `GodotSession.cs`).
- [x] Launcher e jogo recompilados (`build/windows-x86-godot`).
- [ ] Atualizar `docs/VR_MODE.md`.
- [ ] Exportar para `patches/mgs-vr-motion.patch` e conferir que a pilha aplica limpa.
- [ ] Commit só quando o usuário mandar.

## Diário

- 2026-11-24: TODO criado.
- 2026-11-24: etapa 1 construída. Testes de lógica e imagem da lente passam; nada visto no headset.
  Sem commit. Usuário mandou seguir.
- 2026-11-24: etapa 2 construída e compilada; `patches/mgs-vr-motion.patch` regenerado e aplica limpo.
  Sem commit. Próximo: teste do usuário no headset das etapas 1 e 2, depois etapa 3 (Stinger).
- 2026-11-24 (21:59): usuário testou e as duas lentes rodaram a mecânica original. O build já tinha o
  código (launcher e cópia do projeto), e o único portão é `MGS_VR_LENS`. **[deduzido]** a caixa não
  estava marcada (o `settings.xml` real não é visível para o agente: o app Claude enxerga uma cópia
  virtual de AppData). A opção agora vem **ligada por padrão** com campo novo `VrPhysicalLenses`
  (configurações antigas não a desligam), e o log `godot-*.log` mostra `lenses=on/off`. Recompilado.
  Se falhar de novo: ler essa linha primeiro; com `on`, o problema está na detecção do olho/arma.
- 2026-11-25: usuário aprovou as etapas 1 e 2 no headset e mandou commitar. Próximo: etapa 3.
- 2026-11-25: commit `0f55d73` (etapas 1 e 2, só as lentes). Etapa 3 construída, só o executável nativo
  foi recompilado (launcher aberto). Sem commit. Próximo: teste da etapa 3, depois etapa 4 (câmera).
- 2026-11-25: usuário aprovou a etapa 3. Etapa 4 construída e compilada (22:35); 221 testes passam.
  Sem commit desde `0f55d73`. Próximo: teste da câmera, depois itens de "Fim" e os em aberto.
- 2026-11-25: display da câmera e monitor da Nikita construídos (o display do Stinger foi desfeito antes de
  qualquer build). Sem commit desde `0f55d73`. Próximo: teste do usuário.
- 2026-11-25: usuário disse que tudo funcionou e mandou commitar tudo. Itens em aberto: os `[ ]` acima.
- 2026-11-25: cena do heliponto (depois do elevador) errada. **[lido]** `takabe/pad_demo.c` repete botões gravados
  (`s01a/3ff5.c`): L2, duas vezes para o lado, binóculo. Com "all weapons and items" o cartão entra antes na lista
  (`menu_item_open`) e a gravação escolhe os cigarros. **[deduzido]** que foi isso que o usuário viu. Corrigido em
  `patches/mgs-vr-scripted-scenes.patch`, que também desliga as lentes durante `STATE_PADDEMO`
  (`VrScriptedEquipment`, camera.c) e devolve tudo ao sair. Compilado, 221 testes; não jogado. Sem commit.
